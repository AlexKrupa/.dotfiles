# input-tweaks

macOS background program for trackpad gestures and media keys.

| Input                           | Where                 | Action                                                        |
| ------------------------------- | --------------------- | ------------------------------------------------------------- |
| 3 finger swipe up               | Firefox, Chrome, Edge | `Cmd+T` (new tab)                                             |
| 3 finger swipe down             | Firefox, Chrome, Edge | `Cmd+W` (close tab)                                           |
| 3 finger click                  | All apps              | Middle click                                                  |
| Play/pause, next, previous keys | All apps              | Control Spotify. If Spotify does not run, macOS gets the key. |

`install.sh` signs the program with the `Local Code Signing` certificate from the login keychain.
With this signature, macOS keeps the permission after a rebuild.

Install with `./install.sh`. At the first install, give the program permission in System Settings >
Privacy & Security > Device Control and Data Access, then run `./install.sh` again. Remove with
`./uninstall.sh`.

## Click detection

A click becomes a middle click when the trackpad has exactly 3 contacts at mouse down.
`RawTouches.swift` reads the contacts from the private `MultitouchSupport` framework. It counts all
contacts, also hovering or lifting fingers and palms.

Swipes and scroll blocking use the touches from macOS gesture events.

The log `/tmp/local.input-tweaks.log` has the contacts of each middle or right click, and of each
left click that reached 3 contacts. `SUSPECT` marks a click that reached 3 contacts but did not
become a middle click.
