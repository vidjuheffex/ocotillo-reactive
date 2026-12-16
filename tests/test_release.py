"""Test the release command entirely inside a disposable local repository."""

import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class ReleaseTest(unittest.TestCase):
    """Exercise the first release, later bumps and tag validation offline."""

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.env = dict(os.environ, UV_OFFLINE="1", GIT_CONFIG_GLOBAL=os.devnull)
        for key in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "UV_LOCKED"):
            self.env.pop(key, None)
        (self.root / "tools").mkdir()
        shutil.copy(ROOT / "tools/release_reactive.py", self.root / "tools")
        self.changelog = self.root / "CHANGELOG.md"
        self.changelog.write_text(
            "## [Unreleased]\n\n### Added\n\n- First feature\n\n[Unreleased]: example\n"
        )
        (self.root / "pyproject.toml").write_text(
            '[project]\nname = "ocotillo-reactive"\nversion = "0.1.0"\n'
            'requires-python = ">=3.12"\n'
            '[tool.uv.workspace]\nmembers = ["qt"]\n'
            "[tool.uv.sources]\nocotillo-reactive = { workspace = true }\n"
        )
        (self.root / "qt").mkdir()
        self.qt = self.root / "qt/pyproject.toml"
        self.qt.write_text(
            '[project]\nname = "ocotillo-reactive-qt"\nversion = "0.1.0"\n'
            'requires-python = ">=3.12"\ndependencies = ["ocotillo-reactive==0.1.0"]\n'
        )
        self.command("uv", "lock", "--python", sys.executable)
        self.command("git", "init", "-b", "main")
        self.command("git", "config", "user.name", "Test")
        self.command("git", "config", "user.email", "test@example.org")
        self.command("git", "add", ".")
        self.command("git", "commit", "-m", "Prepare release")

    def command(self, *args, success=True):
        result = subprocess.run(
            args,
            cwd=self.root,
            env=self.env,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode == 0, success, result.stderr)
        return result.stdout.strip()

    def release(self, *args, **kwargs):
        return self.command(
            sys.executable, "tools/release_reactive.py", *args, **kwargs
        )

    def test_initial_and_patch(self):
        """Dry runs leave Git untouched and later tags get only their own notes."""
        self.release("--initial", "--dry-run")
        self.assertEqual(self.command("git", "status", "--porcelain"), "")
        self.assertEqual(self.command("git", "tag"), "")
        self.release("--initial", "--no-push")
        self.assertEqual(self.command("git", "tag"), "v0.1.0")
        self.assertEqual(
            self.release("--notes", "v0.1.0"), "### Added\n\n- First feature"
        )
        self.release("--notes", "v0.1.1", success=False)
        self.release("--patch", "--no-push", success=False)

        self.changelog.write_text(
            self.changelog.read_text().replace(
                "## [Unreleased]", "## [Unreleased]\n\nFix"
            )
        )
        self.release("--patch", "--no-push", success=False)
        self.command("git", "commit", "-am", "Document fix")
        self.release("--initial", "--no-push", success=False)
        self.release("--patch", "--no-push")
        self.assertEqual(self.release("--notes", "v0.1.1"), "Fix")
        self.assertIn("compare/v0.1.0...v0.1.1", self.changelog.read_text())
        self.assertEqual(self.command("git", "tag"), "v0.1.0\nv0.1.1")
        self.assertIn('version = "0.1.1"', self.qt.read_text())
        self.assertIn("ocotillo-reactive==0.1.1", self.qt.read_text())
        self.command("uv", "lock", "--check")
        self.assertEqual(self.command("git", "status", "--porcelain"), "")

    def test_mismatched_core_pin(self):
        """Refuse to publish Qt against a previous version of the core."""
        self.release("--initial", "--no-push")
        self.qt.write_text(self.qt.read_text().replace("==0.1.0", "==0.0.9"))
        self.release("--notes", "v0.1.0", success=False)
