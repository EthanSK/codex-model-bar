#!/usr/bin/env python3
"""Exercise real fixture swaps and recovery without touching a running app. — GPT-6.1 Sol"""
import importlib.util
import contextlib
import io
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("install_app", Path(__file__).parents[1] / "scripts/install-app.py")
assert spec is not None and spec.loader is not None
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


class InstallTransactionTests(unittest.TestCase):
    def setUp(self):
        self.scratch = tempfile.TemporaryDirectory(suffix=".noindex")
        self.root = Path(self.scratch.name)
        self.candidate = self.root / "candidate.app"
        self.installed = self.root / "Applications/Codex Model Bar.app"
        self.staging = self.installed.parent / "Codex Model Bar Install Staging.noindex"
        for app, value in [(self.candidate, "new"), (self.installed, "old")]:
            app.mkdir(parents=True)
            (app / "version").write_text(value)
        self.events = []

    def tearDown(self):
        self.scratch.cleanup()

    def install(self, verify=lambda app: None, copy=shutil.copytree, prepare=lambda: None, stop=lambda: None):
        for path in [self.candidate, self.installed, self.staging]:
            self.assertTrue(path.is_relative_to(self.root))
        installer.install_transaction(self.candidate, self.installed, copy, prepare, verify, stop,
                                      lambda app: self.events.append((app / "version").read_text()))

    def test_success_discards_outgoing_bundle_and_entire_staging_root(self):
        def verify(app):
            self.assertEqual((app / "version").read_text(), "new")
            self.assertEqual((self.staging / "outgoing.app/version").read_text(), "old")
        self.install(verify)
        self.assertFalse(self.staging.exists())
        self.assertEqual(list(self.installed.parent.iterdir()), [self.installed])
        self.assertEqual((self.installed / "version").read_text(), "new")

    def test_failed_verification_restores_old_app_and_discards_staging(self):
        def verify(app):
            raise RuntimeError("launch not confirmed")
        with self.assertRaisesRegex(RuntimeError, "launch not confirmed"):
            self.install(verify)
        self.assertEqual((self.installed / "version").read_text(), "old")
        self.assertEqual(self.events, ["old"])
        self.assertFalse(self.staging.exists())

    def test_copy_failure_keeps_current_app_and_cleans_partial_candidate(self):
        def copy(source, target):
            target.mkdir()
            raise OSError("copy failed")
        with self.assertRaisesRegex(OSError, "copy failed"):
            self.install(copy=copy)
        self.assertEqual((self.installed / "version").read_text(), "old")
        self.assertFalse(self.staging.exists())

    def test_preparation_refusal_keeps_current_app(self):
        def prepare():
            raise RuntimeError("busy")
        with self.assertRaisesRegex(RuntimeError, "busy"):
            self.install(prepare=prepare)
        self.assertEqual((self.installed / "version").read_text(), "old")
        self.assertFalse(self.staging.exists())

    def test_existing_staging_owner_is_preserved(self):
        self.staging.mkdir()
        owned = self.staging / "another-owner.txt"
        owned.write_text("keep")
        with self.assertRaises(FileExistsError):
            self.install()
        self.assertEqual(owned.read_text(), "keep")
        self.assertEqual((self.installed / "version").read_text(), "old")

    def test_foreign_file_arriving_during_install_is_preserved(self):
        def verify(app):
            (self.staging / "user-notes.txt").write_text("keep")
        with contextlib.redirect_stderr(io.StringIO()):
            self.install(verify)
        self.assertEqual((self.staging / "user-notes.txt").read_text(), "keep")
        self.assertFalse((self.staging / "outgoing.app").exists())
        self.assertEqual((self.installed / "version").read_text(), "new")

    def test_failed_outgoing_rename_resumes_existing_app(self):
        original_rename = Path.rename
        def rename(path, target):
            if path == self.installed:
                raise PermissionError("cannot replace")
            return original_rename(path, target)
        with patch.object(Path, "rename", rename):
            with self.assertRaisesRegex(PermissionError, "cannot replace"):
                self.install()
        self.assertEqual((self.installed / "version").read_text(), "old")
        self.assertEqual(self.events, ["old"])
        self.assertFalse(self.staging.exists())

    def test_first_install_failure_does_not_leave_failed_candidate(self):
        shutil.rmtree(self.installed)
        def verify(app):
            raise RuntimeError("failed first launch")
        with self.assertRaisesRegex(RuntimeError, "failed first launch"):
            self.install(verify)
        self.assertFalse(self.installed.exists())
        self.assertFalse(self.staging.exists())

    def test_unresolved_stop_preserves_only_active_recovery_transaction(self):
        def verify(app):
            raise RuntimeError("failed launch")
        def stop():
            raise RuntimeError("still running")
        with self.assertRaisesRegex(RuntimeError, "still running"):
            self.install(verify, stop=stop)
        self.assertEqual((self.staging / "outgoing.app/version").read_text(), "old")
        self.assertEqual((self.installed / "version").read_text(), "new")


if __name__ == "__main__":
    unittest.main()
