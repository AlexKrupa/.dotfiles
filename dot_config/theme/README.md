# Theme

`theme` switches the theme of all terminal programs at once. There is one dark theme, one light
theme, and a mode: follow macOS, or force dark or light.

```sh
theme                   # pick a mode or a theme from a list
theme alucard           # set the light theme, because its file says that it is light
theme catppuccin-mocha  # set the dark theme
theme auto              # follow macOS. `theme dark` and `theme light` force a mode
theme apply             # apply the settings again
```

`config.toml` has both themes and the mode. They are the same on all computers.

## How it works

`theme` writes both themes to each program's own config, reloads open programs, and runs
`chezmoi re-add` on the changed files. In a forced mode, it writes the same theme twice, so the
programs need no mode setting. chezmoi runs `theme apply` after an update on another computer.

Ghostty, herdr, bat, tuicr, yazi, and prismantis then follow macOS without `theme`. The other
programs need `theme sync`, which changes only files that chezmoi does not track:

| File                                           | Used by                                          |
| ---------------------------------------------- | ------------------------------------------------ |
| `~/.local/state/theme/active.json`             | `hunk.sh`, diagrams                              |
| `~/.local/state/theme/delta.gitconfig`         | delta, through an `include` in the git config    |
| `~/.claude/themes/current.json`                | Claude Code                                      |
| `~/.claude/mods/md-prompt/hooks/lib/colors.ts` | the `md-prompt` mod                              |

`theme sync` also changes the color scheme of open nvims. The launchd agent `local.theme-sync` runs
it at login and when the macOS preferences file changes, so it can take about 10 seconds. If one of
the files is missing, it creates it. The agent's log is `/tmp/local.theme-sync.log`.

An open tuicr and an open full-file pane of hunk keep their theme until they restart.

`active.json` has the theme name, the appearance (`dark` or `light`), the active `palette`, and the
palettes of both chosen themes under `dark` and `light`. `theme` replaces it before it calls nvim.

## Add a theme

1. Copy a file in `themes/`. The file name is the theme name. It cannot be `auto`, `dark`, `light`,
   `apply`, or `sync`.
2. Set `appearance` to `dark` or `light`.
3. In `[programs]`, set the theme's name in each program. A program without an entry keeps its theme.
   `hunk` is only for the full-file view, because hunk uses the terminal colors.
4. In `[palette]`, set all 11 colors. Claude Code, the `md-prompt` mod, diagrams, and hunk's
   full-file theme use them.
5. Install the theme where it is not built in:
   - nvim: add the plugin next to `catppuccin` in `~/.config/nvim/init.lua`, or a file in
     `~/.config/nvim/colors/`.
   - yazi: run `ya pkg add yazi-rs/flavors:<name>`, or put a flavor in `~/.config/yazi/flavors/`.
   - bat and delta: put a `.tmTheme` file in `~/.config/bat/themes/`, then run `bat cache --build`.
   - herdr: use the closest built-in theme, and set the colors in `[herdr_colors]`.
   - prismantis and hunk: use the closest built-in theme. prismantis has no custom themes.
   - Other programs: put a theme file in the program's own theme folder, for example
     `~/.config/tuicr/themes/`.

starship, lsd, fish, hunk, and the `statusline` mod use the terminal colors, so they follow Ghostty.

## Add a program

Add its config file and the patterns for its dark and light theme settings to `NAME_SETTINGS` in
`~/.local/bin/theme`, then an entry to each theme.

Tests: `python3 ~/.local/share/theme/test_theme.py`.
