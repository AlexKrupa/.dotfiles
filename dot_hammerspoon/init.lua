-- Port of ~/.config/kanata/kanata.kbd for machines where kanata cannot run (no root).
-- Needs only the Accessibility permission. Turn off the Raycast Hyper Key, because Caps Lock is
-- the layer key here.

local event = hs.eventtap.event
local types = event.types
local map = hs.keycodes.map
local userDataProperty = event.properties.eventSourceUserData
local autorepeatProperty = event.properties.keyboardEventAutorepeat

local holdTimeSeconds = 0.2
local tapTimeSeconds = 0.2
-- Marks the events of this script, so that the tap lets them pass
local syntheticMarker = 0x4b414e41

local cag = { ctrl = true, alt = true, cmd = true }
local hyper = { ctrl = true, alt = true, shift = true, cmd = true }

-- hidutil makes Caps Lock and Fn plain keys (F18, F19), which the event tap can rewrite. It needs
-- no root. Like kanata, it changes only the built-in keyboard.
local function setUserKeyMapping(mappings)
  hs.execute(
    [[/usr/bin/hidutil property --matching '{"Built-In":true,"PrimaryUsagePage":1,"PrimaryUsage":6}']]
      .. [[ --set '{"UserKeyMapping":[]] .. mappings .. [[]}']]
  )
end

setUserKeyMapping(
  '{"HIDKeyboardModifierMappingSrc":0x700000039,"HIDKeyboardModifierMappingDst":0x70000006D},'
    .. '{"HIDKeyboardModifierMappingSrc":0xFF00000003,"HIDKeyboardModifierMappingDst":0x70000006E}'
)
hs.shutdownCallback = function()
  setUserKeyMapping("")
end

-- A number is the target key code, a string is a media key, and false blocks the key
local capsLayer = {
  [map.f1] = "BRIGHTNESS_DOWN",
  [map.f2] = "BRIGHTNESS_UP",
  [map.f3] = false,
  [map.f4] = false,
  [map.f5] = false,
  [map.f6] = false,
  [map.f7] = "PREVIOUS",
  [map.f8] = "PLAY",
  [map.f9] = "NEXT",
  [map.f10] = "MUTE",
  [map.f11] = "SOUND_DOWN",
  [map.f12] = "SOUND_UP",
  [map["1"]] = map.f1,
  [map["2"]] = map.f2,
  [map["3"]] = map.f3,
  [map["4"]] = map.f4,
  [map["5"]] = map.f5,
  [map["6"]] = map.f6,
  [map["7"]] = map.f7,
  [map["8"]] = map.f8,
  [map["9"]] = map.f9,
  [map["0"]] = map.f10,
  [map["-"]] = map.f11,
  [map["="]] = map.f12,
  [map.w] = map.up,
  [map.a] = map.left,
  [map.s] = map.down,
  [map.d] = map.right,
  [map.h] = map.left,
  [map.j] = map.down,
  [map.k] = map.up,
  [map.l] = map.right,
}

-- kanata tap-hold-press: hold when another key goes down or after the hold time, tap on an
-- earlier release. A press soon after a tap repeats the tap key.
local tapHoldKeys = {
  [map.f18] = { tapKey = map.escape, layer = capsLayer },
  [map.tab] = { tapKey = map.tab, flags = cag },
}
for _, key in pairs(tapHoldKeys) do
  key.state = "idle"
  key.lastTapSeconds = 0
end

local hyperKeyCode = map.f19
local hyperHeld = false

-- Modifiers that send a key on a short tap with no other input
local modifierTaps = {
  [map.cmd] = { mask = event.rawFlagMasks.deviceLeftCommand, tapKey = map.delete },
  [map.rightcmd] = { mask = event.rawFlagMasks.deviceRightCommand, tapKey = map.forwarddelete },
  [map.rightalt] = { mask = event.rawFlagMasks.deviceRightAlternate, tapKey = map.forwarddelete },
}

-- Physical key code to the layer target that was active at its key down
local pressedTargets = {}

local function nowSeconds()
  return hs.timer.absoluteTime() / 1e9
end

local function copyFlags(flags)
  local result = {}
  for name in pairs(flags) do
    result[name] = true
  end
  return result
end

local function newKey(keyCode, isDown, flags)
  return event
    .newKeyEvent(keyCode, isDown)
    :setFlags(flags)
    :setProperty(userDataProperty, syntheticMarker)
end

local function newMediaKey(name, isDown)
  return event.newSystemKeyEvent(name, isDown):setProperty(userDataProperty, syntheticMarker)
end

local function resolvePendingAsHold()
  for _, key in pairs(tapHoldKeys) do
    if key.state == "pending" then
      key.timer:stop()
      key.state = "hold"
    end
  end
end

local function interruptModifierTaps()
  for _, modifierTap in pairs(modifierTaps) do
    modifierTap.interrupted = true
  end
end

local function activeLayer()
  for _, key in pairs(tapHoldKeys) do
    if key.state == "hold" and key.layer then
      return key.layer
    end
  end
end

local function heldFlags()
  local flags = {}
  for _, key in pairs(tapHoldKeys) do
    if key.state == "hold" and key.flags then
      for name in pairs(key.flags) do
        flags[name] = true
      end
    end
  end
  if hyperHeld then
    for name in pairs(hyper) do
      flags[name] = true
    end
  end
  return flags
end

local function handleTapHoldKey(key, keyEvent, isDown, isRepeat)
  if isDown and not isRepeat then
    resolvePendingAsHold()
    if nowSeconds() - key.lastTapSeconds < tapTimeSeconds then
      key.state = "repress"
    else
      key.state = "pending"
      key.timer = hs.timer.doAfter(holdTimeSeconds, function()
        if key.state == "pending" then
          key.state = "hold"
        end
      end)
      return true
    end
  end

  if key.state == "repress" then
    if not isDown then
      key.state = "idle"
    end
    keyEvent:setKeyCode(key.tapKey)
    return false
  end

  if isDown then
    return true
  end

  local wasPending = key.state == "pending"
  key.state = "idle"
  if not wasPending then
    return true
  end
  key.timer:stop()
  key.lastTapSeconds = nowSeconds()
  local flags = copyFlags(keyEvent:getFlags())
  for name in pairs(heldFlags()) do
    flags[name] = true
  end
  return true, { newKey(key.tapKey, true, flags), newKey(key.tapKey, false, flags) }
end

local function handleKey(keyEvent, isDown, isRepeat)
  local keyCode = keyEvent:getKeyCode()
  if isDown and not isRepeat then
    resolvePendingAsHold()
    local layer = activeLayer()
    pressedTargets[keyCode] = layer and layer[keyCode]
  end
  local target = pressedTargets[keyCode]
  if not isDown then
    pressedTargets[keyCode] = nil
  end

  if target == false then
    return true
  end
  if type(target) == "string" then
    if isDown then
      return true, { newMediaKey(target, true), newMediaKey(target, false) }
    end
    return true
  end

  local held = heldFlags()
  if target == nil and next(held) == nil then
    return false
  end
  local flags = copyFlags(keyEvent:getFlags())
  for name in pairs(held) do
    flags[name] = true
  end
  if target then
    keyEvent:setKeyCode(target)
    -- macOS sets fn on arrow and function keys
    flags.fn = true
  end
  keyEvent:setFlags(flags)
  return false
end

local function handleModifier(keyEvent)
  local keyCode = keyEvent:getKeyCode()
  local modifierTap = modifierTaps[keyCode]
  for otherKeyCode, other in pairs(modifierTaps) do
    if otherKeyCode ~= keyCode then
      other.interrupted = true
    end
  end
  if modifierTap == nil then
    return false
  end

  if keyEvent:rawFlags() & modifierTap.mask ~= 0 then
    modifierTap.pressedSeconds = nowSeconds()
    modifierTap.interrupted = false
    return false
  end

  if modifierTap.interrupted or nowSeconds() - modifierTap.pressedSeconds >= holdTimeSeconds then
    return false
  end
  local flags = copyFlags(keyEvent:getFlags())
  -- Post after the modifier release, so that apps do not see the tap key with the modifier
  hs.timer.doAfter(0, function()
    newKey(modifierTap.tapKey, true, flags):post()
    newKey(modifierTap.tapKey, false, flags):post()
  end)
  return false
end

-- Global, so that garbage collection does not stop the tap
keyboardTap = hs.eventtap.new({
  types.keyDown,
  types.keyUp,
  types.flagsChanged,
  types.leftMouseDown,
  types.rightMouseDown,
  types.otherMouseDown,
}, function(keyEvent)
  if keyEvent:getProperty(userDataProperty) == syntheticMarker then
    return false
  end

  local eventType = keyEvent:getType()
  if eventType == types.flagsChanged then
    return handleModifier(keyEvent)
  end
  if eventType ~= types.keyDown and eventType ~= types.keyUp then
    interruptModifierTaps()
    return false
  end

  local isDown = eventType == types.keyDown
  local isRepeat = keyEvent:getProperty(autorepeatProperty) ~= 0
  if isDown and not isRepeat then
    interruptModifierTaps()
  end

  local keyCode = keyEvent:getKeyCode()
  local tapHoldKey = tapHoldKeys[keyCode]
  if tapHoldKey then
    return handleTapHoldKey(tapHoldKey, keyEvent, isDown, isRepeat)
  end
  if keyCode == hyperKeyCode then
    if isDown and not isRepeat then
      resolvePendingAsHold()
    end
    hyperHeld = isDown
    return true
  end
  return handleKey(keyEvent, isDown, isRepeat)
end)
keyboardTap:start()

-- macOS turns off an event tap after a slow callback or secure input
keyboardTapWatchdog = hs.timer.doEvery(5, function()
  if not keyboardTap:isEnabled() then
    keyboardTap:start()
  end
end)
