# share-focus

Crops a BetterDisplay virtual display stream to match the focused window. Share a single window
instead of your whole screen.

Requires **Aerospace** (tiling WM) and **BetterDisplay** (virtual display). First run needs macOS
accessibility permissions (System Settings > Privacy & Security > Device Control and Data Access).
BetterDisplay also needs "CLI and notification control" enabled in its Application settings.

## Architecture

Two components, no build system:

- `share-focus.swift` - Swift binary. Default mode: reads focused window bounds via Accessibility
  APIs, converts to relative coordinates, calls BetterDisplay CLI to update the crop. With
  `--watch`: daemon that syncs on window drag completion (CGEventTap on mouse events, 50ms
  debounce). Compiled to `share-focus` by `service` on first run and signed with the
  `Local Code Signing` certificate from the login keychain, so the permission stays after a rebuild.
  PID stored in `.cache/watcher.pid`. The subscribe daemon's PID is in `.cache/subscribe.pid`.
- `service` - Bash script managing the sharing lifecycle: finds the main display, creates a
  BetterDisplay virtual display "Sharing", writes config to `.cache/sharing-enabled`, starts the
  watcher.

Data flow: `service start` writes `DisplayName|width height` to `.cache/sharing-enabled`.
`share-focus` reads it, gets window bounds via `kAXFocusedWindowAttribute`, converts to 0.0-1.0
coordinates, and calls `BetterDisplay set -stream -partialOriginX/Y/Width/Height`. Sync triggers: an
`aerospace subscribe` daemon (focus-changed + binding-triggered events, started by `service start`)
and the watch daemon (mouse drags).

## Usage

```bash
# Toggle sharing on/off
./service

# Explicit start/stop/restart
./service start [--aspect W:H] [--downscale N] [--delay MS] [--preview]
./service stop
./service restart [--aspect W:H] [--downscale N] [--delay MS] [--preview]
./service status

# Toggle preview window while sharing
./service preview

# Examples
./service start                      # 16:9 at half resolution (e.g. 1920x1080)
./service start --preview            # same, with floating preview window
./service start --downscale 1        # 16:9 at full 4K resolution
./service start --aspect 4:3         # 4:3 at half resolution
./service start --delay 25           # 25ms delay before reading window bounds

# Manual sync (no-op when sharing is off)
./share-focus

# Recompile after editing Swift source
swiftc share-focus.swift -o share-focus
```

- `--aspect` - virtual display aspect ratio (default: `16:9`)
- `--downscale` - divide resolution by N (default: `2`)
- `--delay` - ms to wait before reading window bounds, for Aerospace transitions (default: `0`)
- `--preview` - open a floating preview window

## Aerospace integration

`service start` runs an `aerospace subscribe --no-send-initial focus-changed binding-triggered`
daemon (PID in `.cache/subscribe.pid`) that calls `share-focus` on every focus change and every
keyboard binding. A reconnect loop re-subscribes if aerospace restarts. `aerospace.toml` needs no
`share-focus` exec calls.

## Design decisions

- **`--aspect` controls the virtual display, not the crop.** The virtual display uses a bounding box
  of the source fitted to the target aspect ratio (e.g. 3840x1620 source + 16:9 = 3840x2160
  virtual). BetterDisplay's partial crop operates in source coordinates, so the crop math stays in
  source space regardless of virtual display AR. Don't remove aspect ratio support to "fix"
  coordinate issues - the two coordinate spaces are independent.

## Key details

- `share-focus` exits silently (exit 0) when sharing is off or bounds can't be read - it runs on
  every focus change, so this is expected.
- BetterDisplay CLI path is hardcoded to
  `/Applications/BetterDisplay.app/Contents/MacOS/BetterDisplay`.
- Only `AXStandardWindow` subrole windows are tracked (not dialogs, banners, etc.).
- Window coordinates are clamped to display bounds before conversion.
- The watch daemon fires on any mouseUp after a drag (including text selection). Harmless - sync is
  idempotent.

## Known limitations

- Display resolution is cached at `service start` in `.cache/sharing-enabled`. If resolution changes
  while sharing (display reconnect, clamshell, etc.), crop coordinates break. Fix:
  `./service restart`.
