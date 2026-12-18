"""Run with the built Home Manager generation as the argument (docs/codex.md)."""

import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile
import tomllib
import unittest


generation = Path(sys.argv.pop(1))
activation = (generation / "activate").read_text().splitlines()
_, python, script, source = shlex.split(next(line for line in activation if "-codex-defaults.py " in line))
source = Path(source)
theme_name = "mocha-context-green.tmTheme"


class CodexDefaults(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.config = self.home / ".codex/config.toml"
        self.theme = self.home / ".codex/themes" / theme_name
        self.state = self.home / ".local/state/nixos/codex-defaults.json"

    def activate(self, defaults=source):
        result = subprocess.run(
            [python, script, defaults], env={**os.environ, "HOME": str(self.home)},
            check=True, capture_output=True, text=True,
        )
        return result.stderr

    def test_fresh_then_edited(self):
        self.assertEqual(self.activate(), "")
        expected = tomllib.loads((source / "tui.toml").read_text())
        self.assertEqual(set(expected), {"tui"})
        self.assertEqual(set(expected["tui"]), {"theme", "status_line", "notifications"})
        self.assertEqual(expected["tui"]["notifications"],
                         ["async-question", "plan-mode-prompt", "approval-requested"])
        self.assertEqual(tomllib.loads(self.config.read_text()), expected)
        self.assertEqual(self.theme.read_bytes(), (source / theme_name).read_bytes())
        for path in (self.theme, self.config):
            self.assertFalse(path.is_symlink())
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)

        local = '[tui]\ntheme="mine"\nstatus_line=[]\nnotifications=false\n'
        self.config.write_text(local)
        self.theme.write_text("local theme")
        self.assertEqual(self.activate(), "")
        self.assertEqual(self.config.read_text(), local)
        self.assertEqual(self.theme.read_text(), "local theme")

    def test_existing_and_new_defaults(self):
        self.config.parent.mkdir()
        local = 'model="local" # keep\n[tui]\ntheme="mine"\nanimations=false\n'
        self.config.write_text(local)
        self.assertEqual(self.activate(), "")
        self.assertTrue(self.config.read_text().startswith(local))
        self.assertNotIn("mine", self.state.read_text())
        self.assertNotIn("local", self.state.read_text())
        # Edit one setting locally, then change every shared default.
        with self.config.open("a") as file:
            file.write('\n[projects."example"]\ntrust_level="trusted"\n')
        self.config.write_text(self.config.read_text().replace('"async-question", ', ''))
        (self.home / "tui.toml").write_text(
            '[tui]\ntheme="new"\nstatus_line=[]\nnotifications=false\n')
        (self.home / theme_name).write_text("new theme")
        self.assertEqual(self.activate(self.home), "")
        config = tomllib.loads(self.config.read_text())
        self.assertTrue(self.config.read_text().startswith(local))
        self.assertEqual(config["projects"]["example"]["trust_level"], "trusted")
        self.assertEqual(config["tui"]["notifications"], ["plan-mode-prompt", "approval-requested"])
        self.assertEqual(config["tui"]["status_line"], [])
        self.assertEqual(self.theme.read_text(), "new theme")
        self.theme.write_text("edited")
        self.assertEqual(self.activate(), "")
        self.assertEqual(self.theme.read_text(), "edited")

    def test_preexisting_theme_and_missing_config(self):
        self.theme.parent.mkdir(parents=True)
        self.theme.write_text("existing theme")
        self.assertEqual(self.activate(), "")
        self.assertEqual(self.theme.read_text(), "existing theme")
        self.assertTrue(self.config.exists())

    def test_invalid_config(self):
        self.config.parent.mkdir()
        self.config.write_text("[broken private content")
        warning = self.activate()
        self.assertIn("Warning", warning)
        self.assertNotIn("private", warning)
        self.assertEqual(self.config.read_text(), "[broken private content")
        self.assertFalse(self.state.exists())

    def test_wrapper(self):
        wrapper = generation / "home-path/bin/codex"
        subprocess.run(["bash", "-n", wrapper], check=True)
        command = wrapper.read_text()
        self.assertIn("@openai/codex@latest", command)
        self.assertIn('"$@"', command)
        self.assertNotIn("notify", command)
        self.assertNotIn("/dev/tty", command)


if __name__ == "__main__":
    unittest.main()
