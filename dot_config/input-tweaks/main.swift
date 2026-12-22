import AppKit

let browserBundleIdentifiers: Set<String> = [
    "org.mozilla.firefox",
    "com.google.Chrome",
    "com.microsoft.edgemac",
]
let fingerCount = 3
enum ClickSource {
    case gesture
    case raw
}
// Decides which finger count turns a click into a middle click. The log has both counts.
let clickSource = ClickSource.gesture
// Fraction of the trackpad height
let swipeDistance: CGFloat = 0.1
// NSEventType.gesture and NSEventType.systemDefined have no CGEventType case
let gestureEventTypeRawValue: UInt32 = 29
let systemDefinedEventTypeRawValue: UInt32 = 14
let keyCodeT: CGKeyCode = 17
let keyCodeW: CGKeyCode = 13
let spotifyBundleIdentifier = "com.spotify.client"
// NX_SUBTYPE_AUX_CONTROL_BUTTONS and NX_KEYTYPE_* from IOKit ev_keymap.h
let mediaKeySubtype: Int16 = 8
let spotifyCommands: [Int: String] = [
    16: "playpause",
    17: "next track",
    18: "previous track",
]

var touchCount = 0
var swipeStart: CGPoint?
// After a swipe, scroll and new swipes stay blocked until all fingers lift
var swipeLocked = false
var momentumBlocked = false
var middleButtonDown = false
var eventTap: CFMachPort?

// Debug log of clicks, to find 3 finger clicks that pass as right clicks
struct Press {
    let button: String
    let downNanoseconds: UInt64
    let touchCountAtDown: Int
    let restingCountAtDown: Int
    let gestureAgeMilliseconds: Double
    let contactsAtDown: [RawContact]
    var maxTouchCount: Int
    // Counts all touches, also the touches that the touching filter drops
    var maxRawTouchCount: Int
    var maxRestingCount: Int
    var phases: Set<String> = []
    var fingerCountDelayMilliseconds: Double?
    var durationMilliseconds: Double?
}
var press: Press?
// Touches that arrive shortly after mouse up still go to the log of the press
let afterUpWindowSeconds = 0.3
let touchPhaseNames: [(NSTouch.Phase, String)] = [
    (.began, "began"),
    (.moved, "moved"),
    (.stationary, "stationary"),
    (.ended, "ended"),
    (.cancelled, "cancelled"),
]
var lastGestureNanoseconds: UInt64 = 0
var restingCount = 0
let logDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    return formatter
}()

func log(_ message: String) {
    fputs("\(logDateFormatter.string(from: Date())) \(message)\n", stderr)
}

func uptimeNanoseconds() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
}

func millisecondsSince(_ nanoseconds: UInt64) -> Double {
    Double(uptimeNanoseconds() - nanoseconds) / 1_000_000
}

func format(_ milliseconds: Double) -> String {
    String(format: "%.1fms", milliseconds)
}

func logPress(_ press: Press) {
    let reachedFingerCount = press.maxTouchCount >= fingerCount
    let pathsDiffer =
        (press.touchCountAtDown == fingerCount) != (press.contactsAtDown.count == fingerCount)
    guard press.button != "left" || reachedFingerCount || pathsDiffer else { return }
    let peakContacts = RawTouches.peakContacts
    let verdict = press.button != "middle" && reachedFingerCount ? "SUSPECT" : "ok"
    let fingerCountDelay = press.fingerCountDelayMilliseconds.map(format) ?? "-"
    let duration = press.durationMilliseconds.map(format) ?? "-"
    log(
        "\(press.button) \(verdict) touchesAtDown=\(press.touchCountAtDown)"
            + " restingAtDown=\(press.restingCountAtDown)"
            + " gestureAgeAtDown=\(format(press.gestureAgeMilliseconds))"
            + " maxTouches=\(press.maxTouchCount) reached\(fingerCount)After=\(fingerCountDelay)"
            + " duration=\(duration) maxRawTouches=\(press.maxRawTouchCount)"
            + " maxResting=\(press.maxRestingCount) phases=\(press.phases.sorted().joined(separator: ","))"
            + " paths=\(pathsDiffer ? "differ" : "agree")"
            + " contactsAtDown=\(press.contactsAtDown.count)\(press.contactsAtDown)"
            + " maxContacts=\(peakContacts.count)\(peakContacts)"
    )
}

func phaseNames(_ touches: Set<NSTouch>) -> Set<String> {
    var names: Set<String> = []
    for touch in touches {
        for (phase, name) in touchPhaseNames where touch.phase.contains(phase) {
            names.insert(name)
        }
    }
    return names
}

func flushPress() {
    if let press { logPress(press) }
    press = nil
}

func averagePosition(_ touches: Set<NSTouch>) -> CGPoint {
    let sum = touches.reduce(CGPoint.zero) { sum, touch in
        CGPoint(x: sum.x + touch.normalizedPosition.x, y: sum.y + touch.normalizedPosition.y)
    }
    let count = CGFloat(touches.count)
    return CGPoint(x: sum.x / count, y: sum.y / count)
}

func isBrowserFrontmost() -> Bool {
    guard let bundleIdentifier = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else {
        return false
    }
    return browserBundleIdentifiers.contains(bundleIdentifier)
}

func sendCommandShortcut(_ keyCode: CGKeyCode) {
    for keyDown in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: keyDown)
        event?.flags = .maskCommand
        event?.post(tap: .cghidEventTap)
    }
}

func trackSwipe(_ position: CGPoint) {
    guard let start = swipeStart else {
        swipeStart = position
        return
    }
    let deltaX = position.x - start.x
    let deltaY = position.y - start.y
    guard abs(deltaY) >= swipeDistance, abs(deltaY) > abs(deltaX) else { return }
    swipeLocked = true
    guard isBrowserFrontmost() else { return }
    // Normalized trackpad coordinates grow upward
    sendCommandShortcut(deltaY > 0 ? keyCodeT : keyCodeW)
}

func handleGesture(_ event: CGEvent) {
    guard let nsEvent = NSEvent(cgEvent: event) else { return }
    let allTouches = nsEvent.allTouches()
    // Touch events alternate with gesture events that have no touches
    guard !allTouches.isEmpty else { return }
    let touches = allTouches.filter { !$0.phase.isDisjoint(with: .touching) }
    touchCount = touches.count
    lastGestureNanoseconds = uptimeNanoseconds()
    restingCount = touches.filter(\.isResting).count
    if var current = press {
        current.maxTouchCount = max(current.maxTouchCount, touchCount)
        current.maxRawTouchCount = max(current.maxRawTouchCount, allTouches.count)
        current.maxRestingCount = max(current.maxRestingCount, allTouches.filter(\.isResting).count)
        current.phases.formUnion(phaseNames(allTouches))
        if touchCount == fingerCount && current.fingerCountDelayMilliseconds == nil {
            current.fingerCountDelayMilliseconds = millisecondsSince(current.downNanoseconds)
        }
        press = current
    }
    if touches.isEmpty { swipeLocked = false }
    if touches.count == fingerCount && !swipeLocked {
        trackSwipe(averagePosition(touches))
    } else {
        swipeStart = nil
    }
}

func shouldBlockScroll(_ event: CGEvent) -> Bool {
    // Momentum scroll continues after the fingers lift, so it follows the scroll that started it
    guard event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0 else { return momentumBlocked }
    // macOS scrolls on 3 finger movement when no system gesture uses 3 fingers
    momentumBlocked = touchCount == fingerCount || swipeLocked
    return momentumBlocked
}

func convertToMiddleButton(_ event: CGEvent, type: CGEventType) {
    event.type = type
    event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(CGMouseButton.center.rawValue))
}

func clickFingerCount() -> Int {
    switch clickSource {
    case .gesture: touchCount
    case .raw: RawTouches.contacts.count
    }
}

func handleMouse(_ type: CGEventType, _ event: CGEvent) {
    switch type {
    // macOS often reports a 3 finger click as a right click
    case .leftMouseDown, .rightMouseDown:
        middleButtonDown = clickFingerCount() == fingerCount
        if middleButtonDown { convertToMiddleButton(event, type: .otherMouseDown) }
        flushPress()
        RawTouches.resetPeak()
        press = Press(
            button: middleButtonDown ? "middle" : type == .rightMouseDown ? "right" : "left",
            downNanoseconds: uptimeNanoseconds(),
            touchCountAtDown: touchCount,
            restingCountAtDown: restingCount,
            gestureAgeMilliseconds: millisecondsSince(lastGestureNanoseconds),
            contactsAtDown: RawTouches.contacts,
            maxTouchCount: touchCount,
            maxRawTouchCount: touchCount,
            maxRestingCount: restingCount
        )
    case .leftMouseDragged, .rightMouseDragged:
        if middleButtonDown { convertToMiddleButton(event, type: .otherMouseDragged) }
    case .leftMouseUp, .rightMouseUp:
        if middleButtonDown { convertToMiddleButton(event, type: .otherMouseUp) }
        middleButtonDown = false
        guard let downNanoseconds = press?.downNanoseconds else { return }
        press?.durationMilliseconds = millisecondsSince(downNanoseconds)
        DispatchQueue.main.asyncAfter(deadline: .now() + afterUpWindowSeconds) {
            if press?.downNanoseconds == downNanoseconds { flushPress() }
        }
    default:
        break
    }
}

// Returns true when the event goes to Spotify and must not reach other apps
func handleMediaKey(_ event: CGEvent) -> Bool {
    guard let nsEvent = NSEvent(cgEvent: event), nsEvent.subtype.rawValue == mediaKeySubtype else {
        return false
    }
    let keyCode = (nsEvent.data1 & 0xFFFF_0000) >> 16
    guard let command = spotifyCommands[keyCode] else { return false }
    guard !NSRunningApplication.runningApplications(withBundleIdentifier: spotifyBundleIdentifier).isEmpty else {
        return false
    }
    let keyDown = (nsEvent.data1 & 0xFF00) >> 8 == 0x0A
    let keyRepeat = nsEvent.data1 & 0x1 == 1
    if keyDown && !keyRepeat {
        // In a separate process, a slow Apple Event or an Automation prompt cannot block the event tap
        let osascript = Process()
        osascript.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        osascript.arguments = ["-e", "tell application id \"\(spotifyBundleIdentifier)\" to \(command)"]
        try? osascript.run()
    }
    return true
}

let callback: CGEventTapCallBack = { _, type, event, _ in
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        log("event tap disabled: \(type == .tapDisabledByTimeout ? "timeout" : "user input")")
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
    case .leftMouseDown, .leftMouseDragged, .leftMouseUp,
        .rightMouseDown, .rightMouseDragged, .rightMouseUp:
        handleMouse(type, event)
    case .scrollWheel:
        if shouldBlockScroll(event) { return nil }
    default:
        if type.rawValue == gestureEventTypeRawValue { handleGesture(event) }
        if type.rawValue == systemDefinedEventTypeRawValue && handleMediaKey(event) { return nil }
    }
    return Unmanaged.passUnretained(event)
}

let cgEventTypes: [CGEventType] = [
    .leftMouseDown, .leftMouseDragged, .leftMouseUp,
    .rightMouseDown, .rightMouseDragged, .rightMouseUp,
    .scrollWheel,
]
let eventTypeRawValues = cgEventTypes.map(\.rawValue)
    + [gestureEventTypeRawValue, systemDefinedEventTypeRawValue]
let eventMask = eventTypeRawValues.reduce(UInt64(0)) { mask, rawValue in mask | (1 << UInt64(rawValue)) }

let promptOption = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
guard AXIsProcessTrustedWithOptions([promptOption: true] as CFDictionary) else {
    fputs(
        "input-tweaks: no Accessibility permission for \(CommandLine.arguments[0]). "
            + "Add it in System Settings > Privacy & Security > Device Control and Data Access, then run install.sh.\n",
        stderr
    )
    // Exit code 0 stops launchd restarts, which show the prompt again
    exit(0)
}

guard let tap = CGEvent.tapCreate(
    tap: .cgSessionEventTap,
    place: .headInsertEventTap,
    options: .defaultTap,
    eventsOfInterest: eventMask,
    callback: callback,
    userInfo: nil
) else {
    fputs("input-tweaks: cannot create the event tap\n", stderr)
    exit(1)
}
eventTap = tap
RawTouches.start()
CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
CFRunLoopRun()
