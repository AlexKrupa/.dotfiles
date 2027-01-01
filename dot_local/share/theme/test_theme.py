"""Tests for ~/.local/bin/theme.

They run it on a temporary home folder with the real configs and with fake `chezmoi`, `fzf`,
`herdr`, `nvim`, `osascript`, and `pgrep`.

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
    ".config/git/config-base",
    ".config/ghostty/config",
    ".config/herdr/config.toml",
    ".config/herdr/plugins/config/persiyanov.reviewr/config.toml",
    ".config/hunk/config.toml",
    ".config/nvim/init.lua",
    ".config/tuicr/config.toml",
    ".config/yazi/theme.toml",
    ".claude/settings.json",
]
FAKE = """#!/bin/sh
echo "$(basename "$0") $*" >>"$HOME/calls"
case "$(basename "$0")" in
  chezmoi) [ "$1" = execute-template ] && echo "${EDITABLE:-true}" ;;
  fzf) cat >/dev/null; echo "$PICK" ;;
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
        for name in ("chezmoi", "fzf", "herdr", "nvim", "osascript", "pgrep"):
            fake = self.home / "bin" / name
            fake.write_text(FAKE)
            fake.chmod(0o755)
        self.theme("dracula")
        (self.home / "calls").unlink()

    def theme(self, *arguments, running="", editable="true", pick=""):
        environment = os.environ | {
            "HOME": str(self.home),
            "PATH": f"{self.home / 'bin'}:{os.environ['PATH']}",
            "TMPDIR": str(self.home / "tmp"),
            "USER": "me",
            "RUNNING": running,
            "EDITABLE": editable,
            "PICK": pick,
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
            if path.is_file() and path.name != "calls"
        }

    def test_switches_every_program(self):
        result = self.theme("catppuccin-mocha")

        self.assertEqual((result.returncode, result.stderr), (0, ""))
        expected = {
            ".config/theme/config.toml": 'theme = "catppuccin-mocha"',
            ".config/bat/config": '--theme="Catppuccin Mocha"',
            ".config/git/config-base": "  syntax-theme = Catppuccin Mocha\n",
            ".config/ghostty/config": "\ntheme = Catppuccin Mocha\n",
            ".config/herdr/config.toml": '[theme]\nname = "catppuccin"\n',
            ".config/herdr/plugins/config/persiyanov.reviewr/config.toml": 'theme = "catppuccin"',
            ".config/hunk/config.toml": 'base = "catppuccin-mocha"\naddedBg = "#1e1e2e"',
            ".config/nvim/init.lua": "vim.cmd.colorscheme 'catppuccin-mocha'",
            ".config/tuicr/config.toml": 'theme = "catppuccin-mocha"',
            ".config/yazi/theme.toml": 'dark = "catppuccin-mocha"',
            ".claude/mods/md-prompt/hooks/lib/colors.ts": 'purple: "#cba6f7"',
        }
        for path, text in expected.items():
            self.assertIn(text, self.read(path))
        settings = json.loads(self.read(".claude/settings.json"))
        options = settings["pluginConfigs"]["prismantis@local-pins"]["options"]
        self.assertEqual(options["theme"], "catppuccin-mocha")
        self.assertEqual(settings["theme"], "custom:current")
        claude = json.loads(self.read(".claude/themes/current.json"))
        self.assertEqual(claude["overrides"]["claude"], "#cba6f7")

    def test_switching_back_restores_every_file(self):
        before = self.files()

        self.theme("catppuccin-mocha")
        self.assertNotEqual(self.files(), before)
        self.theme("dracula")

        self.assertEqual(self.files(), before)

    def test_saves_changed_files_with_one_re_add(self):
        self.theme("catppuccin-mocha")

        saves = [call for call in self.calls().splitlines() if call.startswith("chezmoi re-add")]
        self.assertEqual(len(saves), 1)
        self.assertIn(".config/ghostty/config", saves[0])
        self.assertIn(".config/theme/config.toml", saves[0])

    def test_does_not_save_if_dotfiles_are_not_editable(self):
        self.theme("catppuccin-mocha", editable="false")

        self.assertNotIn("re-add", self.calls())

    def test_apply_uses_the_configured_theme_and_does_not_save(self):
        (self.home / ".config/theme/config.toml").write_text('theme = "catppuccin-mocha"\n')

        result = self.theme("apply", running="herdr ghostty")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('name = "catppuccin"', self.read(".config/herdr/config.toml"))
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
        self.assertIn('theme = "catppuccin-mocha"', self.read(".config/theme/config.toml"))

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
        folder = self.home / "tmp/nvim.me/a"
        folder.mkdir(parents=True)
        for name in ("nvim.1.0", "nvim.2.0"):
            server = socket.socket(socket.AF_UNIX)
            self.addCleanup(server.close)
            server.bind(str(folder / name))
            if name == "nvim.1.0":
                server.listen()

        result = self.theme("catppuccin-mocha")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("nvim.1.0 --remote-expr execute('colorscheme catppuccin-mocha')", self.calls())
        self.assertNotIn("nvim.2.0", self.calls())

    def test_reloads_the_other_nvim_if_one_fails(self):
        fake = self.home / "bin/nvim"
        fake.write_text(FAKE.replace("exit 0", "exit 1"))
        folder = self.home / "tmp/nvim.me/a"
        folder.mkdir(parents=True)
        for name in ("nvim.1.0", "nvim.2.0"):
            server = socket.socket(socket.AF_UNIX)
            self.addCleanup(server.close)
            server.bind(str(folder / name))
            server.listen()

        result = self.theme("catppuccin-mocha")

        self.assertEqual(result.returncode, 1)
        self.assertIn("nvim.1.0", self.calls())
        self.assertIn("nvim.2.0", self.calls())

    def test_lists_open_programs_that_need_a_restart(self):
        result = self.theme("catppuccin-mocha", running="yazi hunk")

        self.assertIn("Restart to see the theme: hunk, yazi\n", result.stdout)

    def test_keeps_a_program_without_an_entry(self):
        path = self.home / ".config/theme/themes/catppuccin-mocha.toml"
        path.write_text(path.read_text().replace('yazi = "catppuccin-mocha"\n', ""))

        result = self.theme("catppuccin-mocha")

        self.assertEqual(result.returncode, 0)
        self.assertIn("not changed: yazi\n", result.stdout)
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
        self.assertIn("no theme `solarized`. Themes: catppuccin-mocha, dracula", result.stderr)
        self.assertEqual(self.files(), before)


if __name__ == "__main__":
    unittest.main()
