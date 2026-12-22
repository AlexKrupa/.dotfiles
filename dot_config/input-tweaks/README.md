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

Two paths count the fingers of a click. `clickSource` in `main.swift` selects the path that decides.

| Path             | Source                                                    | Counts                                                   |
| ---------------- | --------------------------------------------------------- | -------------------------------------------------------- |
| `.gesture`       | Gesture events                                            | Touches that macOS reports as touching                   |
| `.raw` (default) | `RawTouches.swift`, private `MultitouchSupport` framework | All contacts, also hovering or lifting fingers and palms |

The log `/tmp/local.input-tweaks.log` has the counts of both paths for each logged click.
`paths=differ` marks a click where only one path counted 3 fingers.
