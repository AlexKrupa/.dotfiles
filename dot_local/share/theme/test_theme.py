"""Tests for ~/.local/bin/theme.

They run it on a temporary home folder with the real configs and with fake `chezmoi`, `fzf`,
`herdr`, `nvim`, `osascript`, `pgrep`, and `defaults`.

Run: python3 ~/.local/share/theme/test_theme.py
"""

import json
import os
import shutil
import socket
import subprocess
import tempfile
import unittest
from pathlib import Path

HOME = Path.home()
SCRIPT = HOME / ".local/bin/theme"
CONFIGS = [
    ".config/theme/config.toml",
    ".config/bat/config",
    ".config/ghostty/config",
    ".config/herdr/config.toml",
    ".config/hunk/config.toml",
    ".config/nvim/init.lua",
    ".config/tuicr/config.toml",
    ".config/yazi/theme.toml",
    ".claude/settings.json",
]
ACTIVE = ".local/state/theme/active.json"
DELTA = ".local/state/theme/delta.gitconfig"
CLAUDE = ".claude/themes/current.json"
MD_PROMPT = ".claude/mods/md-prompt/hooks/lib/colors.ts"
FAKE = """#!/bin/sh
echo "$(basename "$0") $*" >>"$HOME/calls"
case "$(basename "$0")" in
  chezmoi) [ "$1" = execute-template ] && echo "${EDITABLE:-true}" ;;
  defaults) [ "$MACOS" = dark ] && echo Dark || exit 1 ;;
  fzf) tee "$HOME/list" | grep -- " $PICK " ;;
  pgrep) case " $RUNNING " in *" $2 "*) ;; *) exit 1 ;; esac ;;
esac
exit 0
"""


class ThemeTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = Path(folder.name)
        for config in CONFIGS:
            (self.home / config).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(HOME / config, self.home / config)
        shutil.copytree(HOME / ".config/theme/themes", self.home / ".config/theme/themes")
        (self.home / "bin").mkdir()
        for name in ("chezmoi", "defaults", "fzf", "herdr", "nvim", "osascript", "pgrep"):
            fake = self.home / "bin" / name
            fake.write_text(FAKE)
            fake.chmod(0o755)
        for argument in ("dracula", "alucard", "auto"):
            self.theme(argument)
        (self.home / "calls").unlink()

    def theme(self, *arguments, macos="dark", running="", editable="true", pick="no theme"):
        environment = os.environ | {
            "HOME": str(self.home),
            "PATH": f"{self.home / 'bin'}:{os.environ['PATH']}",
            "TMPDIR": str(self.home / "tmp"),
            "USER": "me",
            "RUNNING": running,
            "EDITABLE": editable,
            "PICK": pick,
            "MACOS": macos,
            "UV_CACHE_DIR": str(HOME / ".cache/uv"),
            "UV_PYTHON_INSTALL_DIR": str(HOME / ".local/share/uv/python"),
        }
        return subprocess.run([SCRIPT, *arguments], env=environment, capture_output=True, text=True)

    def read(self, path):
        return (self.home / path).read_text()

    def calls(self):
        calls = self.home / "calls"
        return calls.read_text() if calls.exists() else ""

    def files(self):
        return {
            path: path.read_bytes()
            for path in self.home.rglob("*")
            if path.is_file()
            and path.name not in ("calls", "list")
            # uv writes lock files to the temporary folder.
            and self.home / "tmp" not in path.parents
        }

    def assert_contains(self, expected):
        for path, text in expected.items():
            self.assertIn(text, self.read(path), path)

    def prismantis(self):
        settings = json.loads(self.read(".claude/settings.json"))
        return settings["pluginConfigs"]["prismantis@local-pins"]["options"]

    def active(self):
        return json.loads(self.read(ACTIVE))

    def open_nvims(self, *names):
        folder = self.home / "tmp/nvim.me/a"
        folder.mkdir(parents=True)
        for name in names:
            server = socket.socket(socket.AF_UNIX)
            self.addCleanup(server.close)
            server.bind(str(folder / name))
            server.listen()

    def test_sets_the_dark_theme_of_every_program(self):
        result = self.theme("catppuccin-mocha")

        self.assertEqual((result.returncode, result.stderr), (0, ""))
        self.assert_contains(
            {
                ".config/theme/config.toml": 'dark = "catppuccin-mocha"\nlight = "alucard"\nmode = "auto"',
                ".config/bat/config": '--theme-dark="Catppuccin Mocha"\n--theme-light="Alucard"',
                ".config/ghostty/config": "\ntheme = light:Alucard,dark:Catppuccin Mocha\n",
                ".config/herdr/config.toml": 'dark_name = "catppuccin"\nlight_name = "catppuccin-latte"\n',
                ".config/hunk/config.toml": 'base = "catppuccin-mocha"\naddedBg = "#1e1e2e"',
                ".config/nvim/init.lua": "{ dark = 'catppuccin-mocha', light = 'alucard' }",
                ".config/tuicr/config.toml": 'theme_dark = "catppuccin-mocha"\ntheme_light = "alucard"',
                ".config/yazi/theme.toml": 'dark = "catppuccin-mocha"\nlight = "alucard"',
                DELTA: 'syntax-theme = "Catppuccin Mocha"\n  light = false',
                MD_PROMPT: 'purple: "#cba6f7"',
            }
        )
        self.assertEqual(self.prismantis()["theme"], "catppuccin-mocha")
        self.assertEqual(self.prismantis()["themeLight"], "rose-pine-dawn")
        claude = json.loads(self.read(CLAUDE))
        self.assertEqual((claude["base"], claude["overrides"]["claude"]), ("dark", "#cba6f7"))
        self.assertIn(
            "Dark theme: catppuccin-mocha\nLight theme: alucard\nMode: auto (dark now)\n",
            result.stdout,
        )
        self.assertNotIn("shows", result.stdout)

    def test_every_theme_sets_every_program(self):
        for path in sorted((self.home / ".config/theme/themes").iterdir()):
            with self.subTest(path.stem):
                result = self.theme(path.stem)

                self.assertEqual((result.returncode, result.stderr), (0, ""))
                self.assertNotIn("No entry", result.stdout)

    def test_saves_a_light_theme_while_dark_is_active(self):
        path = self.home / ".config/theme/themes/latte.toml"
        text = self.read(".config/theme/themes/alucard.toml")
        path.write_text(text.replace('bat = "Alucard"', 'bat = "Catppuccin Latte"'))

        result = self.theme("latte")

        self.assertEqual((result.returncode, result.stderr), (0, ""))
        self.assertIn("`latte` shows when macOS is light.\n", result.stdout)
        self.assertIn('light = "latte"', self.read(".config/theme/config.toml"))
        self.assertIn(
            '--theme-dark="Dracula"\n--theme-light="Catppuccin Latte"',
            self.read(".config/bat/config"),
        )
        self.assertEqual(self.active()["theme"], "dracula")

    def test_says_how_to_show_a_theme_of_the_other_forced_mode(self):
        self.theme("dark")

        result = self.theme("alucard")

        self.assertIn("`alucard` shows after `theme light`.\n", result.stdout)

    def test_forced_light_mode_sets_the_light_theme_twice(self):
        result = self.theme("light")

        self.assertEqual((result.returncode, result.stderr), (0, ""))
        self.assertIn("Mode: light\n", result.stdout)
        herdr = self.read(".config/herdr/config.toml")
        self.assertEqual(herdr.count('accent = "#644ac9"'), 2)
        self.assert_contains(
            {
                ".config/theme/config.toml": 'dark = "dracula"\nlight = "alucard"\nmode = "light"',
                ".config/bat/config": '--theme-dark="Alucard"\n--theme-light="Alucard"',
                ".config/ghostty/config": "\ntheme = light:Alucard,dark:Alucard\n",
                ".config/herdr/config.toml": 'dark_name = "catppuccin-latte"\nlight_name = "catppuccin-latte"\n',
                ".config/hunk/config.toml": '[themes.full-file-dark]\nbase = "rose-pine-dawn"\naddedBg = "#fffbeb"',
                ".config/nvim/init.lua": "{ dark = 'alucard', light = 'alucard' }",
                ".config/tuicr/config.toml": 'theme_dark = "alucard"\ntheme_light = "alucard"',
                ".config/yazi/theme.toml": 'dark = "alucard"\nlight = "alucard"',
                DELTA: 'syntax-theme = "Alucard"\n  light = true',
            }
        )
        self.assertEqual(self.prismantis()["theme"], "rose-pine-dawn")
        active = self.active()
        self.assertEqual((active["theme"], active["appearance"]), ("alucard", "light"))
        self.assertEqual(active["dark"]["background"], "#282a36")

    def test_forced_dark_mode_ignores_macos(self):
        self.theme("dark", macos="light")

        self.assertIn("theme = light:Dracula,dark:Dracula\n", self.read(".config/ghostty/config"))
        self.assertEqual(self.active()["appearance"], "dark")

    def test_writes_the_active_palette_and_both_palettes(self):
        self.theme("apply", macos="light")

        active = self.active()
        self.assertEqual((active["theme"], active["appearance"]), ("alucard", "light"))
        self.assertEqual(active["palette"], active["light"])
        self.assertEqual(active["light"]["background"], "#fffbeb")
        self.assertEqual(active["dark"]["background"], "#282a36")
        self.assertEqual({len(active[key]) for key in ("palette", "dark", "light")}, {11})

    def test_sync_after_a_macos_switch_changes_only_local_state(self):
        self.open_nvims("nvim.1.0")
        before = self.files()

        result = self.theme("sync", macos="light")

        self.assertEqual((result.returncode, result.stderr), (0, ""))
        after = self.files()
        changed = {
            str(path.relative_to(self.home)) for path in after if after[path] != before.get(path)
        }
        self.assertEqual(changed, {ACTIVE, DELTA, CLAUDE, MD_PROMPT})
        self.assertEqual(self.active()["appearance"], "light")
        claude = json.loads(self.read(CLAUDE))
        self.assertEqual((claude["base"], claude["overrides"]["claude"]), ("light", "#644ac9"))
        self.assertIn("execute('colorscheme alucard')", self.calls())
        self.assertNotIn("chezmoi", self.calls())

        self.theme("sync", macos="dark")
        self.assertEqual(self.files(), before)

    def test_sync_does_nothing_if_macos_did_not_switch(self):
        self.open_nvims("nvim.1.0")
        before = self.files()

        result = self.theme("sync")

        self.assertEqual((result.returncode, result.stdout), (0, ""))
        self.assertEqual(self.files(), before)
        self.assertNotIn("nvim", self.calls())

    def test_sync_and_apply_create_a_missing_active_file(self):
        before = self.files()
        for command in ("sync", "apply"):
            with self.subTest(command):
                shutil.rmtree(self.home / ".local/state/theme")

                result = self.theme(command)

                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(self.files(), before)
                self.assertNotIn("re-add", self.calls())

    def test_rejects_a_theme_without_an_appearance(self):
        path = self.home / ".config/theme/themes/new.toml"
        path.write_text("[programs]\n[palette]\n")
        before = self.files()

        result = self.theme("new")

        self.assertEqual(result.returncode, 1)
        self.assertIn("`appearance`", result.stderr)
        self.assertEqual(self.files(), before)

    def test_rejects_a_theme_without_all_tables_and_colors(self):
        text = self.read(".config/theme/themes/dracula.toml")
        path = self.home / ".config/theme/themes/new.toml"
        for removed, expected in (
            ('background = "#282a36"\n', "background"),
            ("[programs]\n", "`[programs]`"),
        ):
            with self.subTest(expected):
                self.assertIn(removed, text)
                path.write_text(text.replace(removed, ""))
                before = self.files()

                result = self.theme("new")

                self.assertEqual(result.returncode, 1)
                self.assertIn("theme: ", result.stderr)
                self.assertIn(expected, result.stderr)
                self.assertEqual(self.files(), before)

    def test_switching_back_restores_every_file(self):
        before = self.files()

        for argument, back in (
            ("catppuccin-mocha", "dracula"),
            ("light", "auto"),
            ("dark", "auto"),
        ):
            with self.subTest(argument):
                self.theme(argument)
                self.assertNotEqual(self.files(), before)
                self.theme(back)

                self.assertEqual(self.files(), before)

    def test_saves_changed_files_with_one_re_add(self):
        self.theme("catppuccin-mocha")

        saves = [call for call in self.calls().splitlines() if call.startswith("chezmoi re-add")]
        self.assertEqual(len(saves), 1)
        self.assertIn(".config/ghostty/config", saves[0])
        self.assertIn(".config/theme/config.toml", saves[0])
        for path in (ACTIVE, DELTA, CLAUDE, MD_PROMPT):
            self.assertNotIn(path, saves[0])

    def test_does_not_save_if_dotfiles_are_not_editable(self):
        self.theme("catppuccin-mocha", editable="false")

        self.assertNotIn("re-add", self.calls())

    def test_apply_uses_the_configured_theme_and_does_not_save(self):
        config = self.home / ".config/theme/config.toml"
        config.write_text('dark = "catppuccin-mocha"\nlight = "alucard"\nmode = "auto"\n')

        result = self.theme("apply", running="herdr ghostty")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('dark_name = "catppuccin"', self.read(".config/herdr/config.toml"))
        self.assertIn("herdr server reload-config", self.calls())
        self.assertIn("reload_config", self.calls())
        self.assertNotIn("re-add", self.calls())

    def test_does_not_start_programs_that_are_closed(self):
        self.theme("catppuccin-mocha")

        self.assertNotIn("osascript", self.calls())
        self.assertNotIn("reload-config", self.calls())

    def test_switches_to_the_theme_picked_from_the_list(self):
        result = self.theme(pick="catppuccin-mocha")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('dark = "catppuccin-mocha"', self.read(".config/theme/config.toml"))

    def test_lists_the_modes_and_themes_and_marks_the_chosen_ones(self):
        self.theme(pick="light")

        self.assertIn('mode = "light"', self.read(".config/theme/config.toml"))
        lines = [line.split(maxsplit=1) for line in self.read("list").splitlines()]
        self.assertEqual(
            [line[1].split() for line in lines if line[0] == "●"],
            [["auto", "mode"], ["alucard", "light", "theme"], ["dracula", "dark", "theme"]],
        )
        self.assertEqual(len(lines), 3 + len(list((self.home / ".config/theme/themes").iterdir())))

    def test_changes_nothing_if_the_list_is_closed(self):
        before = self.files()

        result = self.theme()

        self.assertEqual((result.returncode, result.stdout), (0, ""))
        self.assertEqual(self.files(), before)
        self.assertNotIn("re-add", self.calls())

    def test_shows_how_to_save_after_a_failed_re_add(self):
        fake = self.home / "bin/chezmoi"
        fake.write_text(FAKE.replace("exit 0", '[ "$1" != re-add ]'))

        result = self.theme("catppuccin-mocha")

        self.assertEqual(result.returncode, 1)
        self.assertIn("To save the theme, run: chezmoi re-add ", result.stderr)
        self.assertIn(".config/theme/config.toml", result.stderr)

    def test_reloads_open_nvim_and_skips_stale_sockets(self):
        self.open_nvims("nvim.1.0")
        stale = socket.socket(socket.AF_UNIX)
        self.addCleanup(stale.close)
        stale.bind(str(self.home / "tmp/nvim.me/a/nvim.2.0"))

        result = self.theme("catppuccin-mocha")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(
            "nvim.1.0 --remote-expr execute('colorscheme catppuccin-mocha')", self.calls()
        )
        self.assertNotIn("nvim.2.0", self.calls())

    def test_reloads_the_other_nvim_if_one_fails(self):
        fake = self.home / "bin/nvim"
        fake.write_text(FAKE.replace("exit 0", "exit 1"))
        self.open_nvims("nvim.1.0", "nvim.2.0")

        result = self.theme("catppuccin-mocha")

        self.assertEqual(result.returncode, 1)
        self.assertIn("nvim.1.0", self.calls())
        self.assertIn("nvim.2.0", self.calls())

    def test_lists_open_programs_that_need_a_restart(self):
        result = self.theme("catppuccin-mocha", running="yazi tuicr")

        self.assertIn("Restart to see the theme: tuicr, yazi\n", result.stdout)

    def test_keeps_a_program_without_an_entry(self):
        path = self.home / ".config/theme/themes/catppuccin-mocha.toml"
        path.write_text(path.read_text().replace('yazi = "catppuccin-mocha"\n', ""))

        result = self.theme("catppuccin-mocha")

        self.assertEqual(result.returncode, 0)
        self.assertIn("No entry in catppuccin-mocha, not changed: yazi\n", result.stdout)
        self.assertIn('dark = "dracula"', self.read(".config/yazi/theme.toml"))

    def test_switches_the_others_if_one_program_fails(self):
        (self.home / ".config/ghostty/config").write_text("font-size = 14\n")

        result = self.theme("catppuccin-mocha")

        self.assertEqual(result.returncode, 1)
        self.assertIn("Failed: ghostty: expected 1 theme setting", result.stderr)
        self.assertIn('dark = "catppuccin-mocha"', self.read(".config/yazi/theme.toml"))

    def test_rejects_an_unknown_theme(self):
        before = self.files()

        result = self.theme("solarized")

        self.assertEqual(result.returncode, 1)
        self.assertIn(
            "no theme `solarized`. Themes: alucard, catppuccin-frappe, ", result.stderr
        )
        self.assertEqual(self.files(), before)


if __name__ == "__main__":
    unittest.main()
