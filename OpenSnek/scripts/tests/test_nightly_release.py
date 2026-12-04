"""Check nightly planning against real commit graphs without publishing a release."""
from datetime import datetime, timezone
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "nightly_release.py"


class NightlyPlanTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.output = self.root / "output"
        # A pre-push hook exports GIT_DIR for the real checkout.
        self.env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
        self.env.update(GITHUB_OUTPUT=str(self.output), PATH=f"{self.root}:{os.environ['PATH']}")
        gh = self.root / "gh"
        gh.write_text('#!/bin/sh\ncat published\n')
        gh.chmod(0o755)
        (self.root / "published").write_text("")
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.name", "Nightly Test")
        self.git("config", "user.email", "test@example.org")
        self.commit("base")
        self.git("tag", "v1.5.1")

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root, env=self.env, text=True).strip()

    def commit(self, message):
        self.git("commit", "-q", "--allow-empty", "-m", message)

    def publish(self, published_at="2026-11-29T07:17:00Z"):
        tag = "nightly-1.5.2-nightly.10.1"
        self.git("tag", tag)
        (self.root / "published").write_text(f"{published_at}\t{tag}\n")

    def plan(self):
        self.output.write_text("")
        subprocess.run([sys.executable, SCRIPT], env=self.env, cwd=self.root,
                       check=True, capture_output=True)
        return dict(line.split("=", 1) for line in self.output.read_text().splitlines())

    def test_bootstrap_skip_equal_and_build_descendant(self):
        self.assertEqual(self.plan(), dict(sha=self.git("rev-parse", "HEAD"),
                                           version_prefix="1.5.2-nightly", previous=""))
        self.publish()
        self.assertEqual(self.plan(), {})
        self.commit("new changes")
        self.git("tag", "v1.5.2-rc.2")
        self.git("tag", "v1.5.2-rc.10")
        self.assertEqual(self.plan(), dict(sha=self.git("rev-parse", "HEAD"),
                                           version_prefix="1.5.2-rc.10.nightly",
                                           previous="nightly-1.5.2-nightly.10.1"))
        self.git("tag", "v1.5.2")
        self.assertEqual(self.plan()["version_prefix"], "1.5.3-nightly")

    def test_scheduled_check_recovers_until_published_then_preserves_manual_dispatch(self):
        self.env["GITHUB_EVENT_NAME"] = "schedule"
        self.publish("2000-01-01T07:17:00Z")
        self.commit("missed nightly")
        self.assertEqual(self.plan()["sha"], self.git("rev-parse", "HEAD"))
        # A missed trigger or failed build leaves the same public baseline for a retry.
        self.assertEqual(self.plan()["sha"], self.git("rev-parse", "HEAD"))
        self.git("tag", "nightly-recovery")
        today = datetime.now(timezone.utc).date()
        with (self.root / "published").open("a") as records:
            records.write(f"{today}T00:00:00Z\tnightly-recovery\n")
        self.commit("later change")
        self.assertEqual(self.plan(), {})
        self.env["GITHUB_EVENT_NAME"] = "workflow_dispatch"
        self.assertEqual(self.plan()["sha"], self.git("rev-parse", "HEAD"))

    def test_skip_behind_and_diverged_history(self):
        self.commit("published")
        self.publish()
        self.git("checkout", "-q", "-b", "alternative", "HEAD^")
        self.assertEqual(self.plan(), {})
        self.commit("different history")
        self.assertEqual(self.plan(), {})

    def test_lookup_failure_does_not_bootstrap(self):
        (self.root / "published").unlink()
        with self.assertRaises(subprocess.CalledProcessError):
            self.plan()
        self.assertEqual(self.output.read_text(), "")
