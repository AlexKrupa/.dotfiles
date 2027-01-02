---
name: android-capture
description: >-
  Use when the user asks for screenshots, a screen recording, or a video of an Android app on a
  device or emulator: for a PR or MR, before and after a change, in light and dark mode, or as a
  visual diff of two states. Also use when a PR draft for an Android UI change needs media and the
  user asks for it.
argument-hint: "[target]"
allowed-tools:
  - Bash(bash ${CLAUDE_SKILL_DIR}/capture.sh *)
  - Bash(~/.config/agents/bin/git-diff-context.sh *)
---

# android-capture

Captures screenshots and videos of an Android app for a reviewer. The files are easy to read and
small enough to upload.

`capture.sh` in this directory handles the repeatable steps. Its header lists the commands and the
exit codes. Run it as `bash <skill folder>/capture.sh <command>`. Prefer the `android` CLI (the
`android-cli` skill). Use `adb` and `emulator` for what it does not support: recording, input, and
device settings.

## Select the scenario

Work out the scenario from the request, the diff, and the conversation. You can combine the rows
below, for example before and after in both light and dark mode. If nothing suggests otherwise, take
one light-mode screenshot of the changed screen with the current code.

| Axis         | Capture it when                                                                   |
| ------------ | --------------------------------------------------------------------------------- |
| Before/after | the user asks, or the media is for a PR draft of a change to an existing screen   |
| Light/dark   | the user asks, or the diff changes the theme, colors, or `values-night` resources |
| Video        | the change is an animation, a transition, a gesture, or a multi-step flow         |
| Diff         | the user asks for a diff or a comparison image of two states                      |

If the diff changes the reference images of screenshot tests, the reviewer can see the image diffs
in the MR. Do not capture anything unless the user asks.

## Output path

- A PR draft is in progress: the `media` path of `pr-path.sh`. Use the names `before.png`,
  `after.png`, `after-dark.png`, `diff.png`, and `demo.mp4`. If two files would get the same name,
  add the state to the names.
- Otherwise: `capture.sh path <label> <ext>` gives a path in `~/Downloads`. The label is the screen
  and the state, for example `settings-dark`.

## Capture

1. Find the device with `android info`. If no device is connected, pick an AVD from
   `android emulator list` and start it the way the user's instructions say, for example with
   `android-tui-herdr open <avd>` in herdr. If they say nothing, use `android emulator start <avd>`.
   If more than one device is connected, ask the user which one to use and set `ANDROID_SERIAL`.
2. Build and install the app with the task from the project docs, or with `android run`. The project
   docs also explain how to log in and get test data.
3. Run `capture.sh statusbar clean`. This fixes the clock and the battery level, so that they do not
   show up in a diff.
4. Go to the changed screen. If the project docs have a deep link to it, use the deep link.
   Otherwise, follow the `android-cli` skill to read the screen and tap.
5. Wait until the screen is idle, without a loading indicator, keyboard, system dialog, or running
   animation.
6. Capture:
   - Screenshot: `capture.sh shot <path>`.
   - Video: `capture.sh record start`, do the steps with `adb shell input`, then
     `capture.sh record stop <path>`. Keep the video short and show only the change.
   - Dark mode: `capture.sh night on`, capture, then `capture.sh night off`.
7. Before/after: capture "before" on the parent commit, then "after" on the branch, with the same
   steps and the same device state.
   1. If the working tree is not clean, stop and tell the user.
   2. Get the parent from `diff-base` of the PR draft, or with
      `~/.config/agents/bin/git-diff-context.sh --parent-only`.
   3. Run `git switch --detach <parent>`, build, install, and capture "before".
   4. Run `git switch -`. Do this even if step 3 fails. Then build, install, and capture "after".
8. Diff: `capture.sh diff <before> <after> <path>`. If `changed_pixels` is `0`, tell the user. You
   probably captured a screen that the change does not affect.
9. Run `capture.sh statusbar reset`.
10. Look at each image before you report it. If it does not show the changed screen in the correct
    state, capture it again.

## Reply

List each file with its scenario, for example `after, dark: <path>`. If a PR draft is in progress,
`draft-pr` embeds the files.
