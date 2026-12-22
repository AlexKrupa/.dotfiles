import AppKit
import os

// Layout of MTTouch in the private MultitouchSupport framework
private struct MultitouchContact {
    struct Point {
        var x: Float
        var y: Float
    }
    struct Vector {
        var position: Point
        var velocity: Point
    }
    var frame: Int32
    var timestamp: Double
    var identifier: Int32
    var stage: Int32
    var fingerIdentifier: Int32
    var handIdentifier: Int32
    var normalized: Vector
    var size: Float
    var pressure: Float
    var angle: Float
    var majorAxis: Float
    var minorAxis: Float
    var absolute: Vector
    var unknown14: Int32
    var unknown15: Int32
    var density: Float
}

struct RawContact: CustomStringConvertible {
    // 1-2: near the surface, 3-4: touching, 5-7: lifting
    let stage: Int32
    let size: Float
    let majorAxis: Float
    let minorAxis: Float
    // Fractions of the trackpad, from the bottom left corner
    let x: Float
    let y: Float

    var description: String {
        String(format: "s%d:size%.2f:axes%.1fx%.1f:at%.2f,%.2f", stage, size, majorAxis, minorAxis, x, y)
    }
}

/// Trackpad contacts before macOS filters them, also contacts that hover or lift
enum RawTouches {
    private typealias FrameCallback = @convention(c) (
        UnsafeRawPointer?, UnsafeRawPointer?, Int32, Double, Int32
    ) -> Void
    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias SetCallback = @convention(c) (UnsafeRawPointer, FrameCallback) -> Bool
    private typealias Start = @convention(c) (UnsafeRawPointer, Int32) -> Int32
    private typealias Stop = @convention(c) (UnsafeRawPointer) -> Int32

    private struct Framework {
        let createList: CreateList
        let register: SetCallback
        let unregister: SetCallback
        let start: Start
        let stop: Stop

        init?() {
            let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
            guard let library = dlopen(path, RTLD_NOW),
                let createList = dlsym(library, "MTDeviceCreateList"),
                let register = dlsym(library, "MTRegisterContactFrameCallback"),
                let unregister = dlsym(library, "MTUnregisterContactFrameCallback"),
                let start = dlsym(library, "MTDeviceStart"),
                let stop = dlsym(library, "MTDeviceStop")
            else { return nil }
            self.createList = unsafeBitCast(createList, to: CreateList.self)
            self.register = unsafeBitCast(register, to: SetCallback.self)
            self.unregister = unsafeBitCast(unregister, to: SetCallback.self)
            self.start = unsafeBitCast(start, to: Start.self)
            self.stop = unsafeBitCast(stop, to: Stop.self)
        }
    }

    private struct State {
        var current: [RawContact] = []
        var peak: [RawContact] = []
    }

    // The framework calls back on its own thread
    private static let state = OSAllocatedUnfairLock(initialState: State())
    private static var devices: CFArray?

    private static let frameCallback: FrameCallback = { _, data, count, _, _ in
        let contacts = UnsafeBufferPointer(
            start: data?.assumingMemoryBound(to: MultitouchContact.self),
            count: data == nil ? 0 : Int(count)
        ).map {
            RawContact(
                stage: $0.stage, size: $0.size, majorAxis: $0.majorAxis, minorAxis: $0.minorAxis,
                x: $0.normalized.position.x, y: $0.normalized.position.y
            )
        }
        state.withLock {
            $0.current = contacts
            if contacts.count > $0.peak.count { $0.peak = contacts }
        }
    }

    static var contacts: [RawContact] { state.withLock { $0.current } }

    /// The frame with the most contacts since the last `resetPeak()`
    static var peakContacts: [RawContact] { state.withLock { $0.peak } }

    static func resetPeak() {
        state.withLock { $0.peak = $0.current }
    }

    static func start() {
        guard let framework = Framework() else {
            log("raw touches: cannot load MultitouchSupport")
            return
        }
        connect(framework)
        // Frames can stop after sleep
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in connect(framework) }
    }

    private static func connect(_ framework: Framework) {
        for device in pointers(devices) {
            _ = framework.unregister(device, frameCallback)
            _ = framework.stop(device)
        }
        state.withLock { $0 = State() }
        devices = framework.createList()?.takeRetainedValue()
        for device in pointers(devices) {
            let registered = framework.register(device, frameCallback)
            let status = framework.start(device, 0)
            if !registered || status != 0 {
                log("raw touches: cannot start a device, registered=\(registered) status=\(status)")
            }
        }
        log("raw touches: \(pointers(devices).count) device(s)")
    }

    private static func pointers(_ devices: CFArray?) -> [UnsafeRawPointer] {
        guard let devices else { return [] }
        return (0..<CFArrayGetCount(devices)).compactMap { CFArrayGetValueAtIndex(devices, $0) }
    }
}
