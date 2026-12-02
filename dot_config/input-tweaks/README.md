# input-tweaks

macOS background program for trackpad gestures and media keys.

| Input | Where | Action |
| --- | --- | --- |
| 3 finger swipe up | Firefox, Chrome, Edge | `Cmd+T` (new tab) |
| 3 finger swipe down | Firefox, Chrome, Edge | `Cmd+W` (close tab) |
| 3 finger click | All apps | Middle click |
| Play/pause, next, previous keys | All apps | Control Spotify. If Spotify does not run, macOS gets the key. |

`install.sh` signs the program with the `Local Code Signing` certificate from the login keychain.
With this signature, macOS keeps the permission after a rebuild.

Install with `./install.sh`. At the first install, give the program permission in System Settings >
Privacy & Security > Device Control and Data Access, then run `./install.sh` again. Remove with
`./uninstall.sh`.
