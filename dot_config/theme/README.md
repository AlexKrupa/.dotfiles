# Theme

`theme` switches the theme of all terminal programs at once. `config.toml` has the active theme, and
it is the same on all computers.

```sh
theme                   # pick a theme from a list
theme catppuccin-mocha  # switch to a theme
theme apply             # apply the active theme again
```

The command changes the theme in each program's own config, reloads open programs, and runs
`chezmoi re-add` on the changed files. chezmoi runs `theme apply` after an update on another
computer.

## Add a theme

1. Copy a file in `themes/`. The file name is the theme name.
2. In `[programs]`, set the theme's name in each program. A program without an entry keeps its theme.
3. In `[palette]`, set the colors. Claude Code, the `md-prompt` mod, and hunk's full-file theme use
   them.
4. Install the theme where it is not built in:
   - nvim: add the plugin next to `catppuccin` in `~/.config/nvim/init.lua`.
   - yazi: run `ya pkg add yazi-rs/flavors:<name>`.
   - bat and delta: put a `.tmTheme` file in `~/.config/bat/themes/`, then run `bat cache --build`.
   - Other programs: put a theme file in the program's own theme folder, for example
     `~/.config/tuicr/themes/`.

starship, lsd, fish, and the `statusline` mod use the terminal colors, so they follow Ghostty.

## Add a program

Add its config file and a pattern for its theme setting to `NAME_SETTINGS` in `~/.local/bin/theme`,
then an entry to each theme.

Tests: `python3 ~/.local/share/theme/test_theme.py`.
