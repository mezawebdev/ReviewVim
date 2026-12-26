"""Exercise the installed CLI against a local release remote, without downloads."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]

# Use real bundle selection, substituting a small file for downloaded plugins.
INSTALL = """\
set -eu
app=$PWD
. "$app/libexec/site.sh"
if [ -f "$REVIEW_SITE/.ready" ]; then exit 0; fi
mkdir -p "$REVIEW_SITE"
cp nvim/lazy-lock.json "$REVIEW_SITE/pins"
touch "$REVIEW_SITE/.ready"
"""


class UpdateTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="reviewvim-")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        self.origin = self.home / "release source"
        self.app = self.home / "installed distribution"
        self.project = self.home / "project under review"
        self.env = {k: v for k, v in os.environ.items() if not k.startswith(("GIT_", "XDG_"))}
        self.env.update(HOME=str(self.home), GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1",
                        GIT_AUTHOR_NAME="Test", GIT_AUTHOR_EMAIL="test@example.invalid",
                        GIT_COMMITTER_NAME="Test", GIT_COMMITTER_EMAIL="test@example.invalid")
        for repo in (self.origin, self.project):
            repo.mkdir()
            self.git("init", "-q", "-b", "main", "--template=", cwd=repo)
        for name in ("bin/rvim", "libexec/site.sh", "libexec/update.py", ".gitignore"):
            path = self.origin / name
            path.parent.mkdir(exist_ok=True)
            shutil.copy(ROOT / name, path)
        (self.origin / "nvim").mkdir()
        for name in ("nvim/init.lua", "libexec/parsers.lua", "libexec/package.json", "libexec/package-lock.json"):
            (self.origin / name).touch()
        (self.origin / "libexec/install.sh").write_text(INSTALL)
        self.start = self.publish("initial")
        self.git("clone", "-q", str(self.origin), str(self.app), cwd=self.home)
        for command in ("rvim", "review"):
            (self.home / command).symlink_to(self.app / "bin/rvim")
        subprocess.run(["sh", "libexec/install.sh"], cwd=self.app, env=self.env, check=True)

    def git(self, *args, cwd=None):
        return subprocess.check_output(["git", *args], cwd=cwd or self.origin, env=self.env, text=True).strip()

    def publish(self, label):
        (self.origin / "nvim/lazy-lock.json").write_text(label)
        self.git("add", ".")
        self.git("commit", "-qm", label)
        return self.git("rev-parse", "HEAD")

    def update(self, error=None, command="rvim", args=("--update",)):
        env = dict(self.env, GIT_DIR=str(self.project / ".git"), GIT_WORK_TREE=str(self.project))
        result = subprocess.run([str(self.home / command), *args], cwd=self.project, env=env,
                                capture_output=True, text=True, timeout=15)
        if error:
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(error, result.stderr)
            self.assertEqual(self.git("rev-parse", "HEAD", cwd=self.app), self.start)
        else:
            self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout

    def test_stable_release_from_distribution_not_caller(self):
        profile = self.home / ".config/rvim/lazy-lock.json"
        profile.parent.mkdir(parents=True)
        profile.write_text("personal pins")
        self.git("tag", "v99.0.0", cwd=self.app)  # local-only
        self.git("tag", "v1.9.9")
        stable = self.publish("new pins")
        self.git("tag", "-a", "v1.10.0", "-m", "stable")
        self.publish("preview")
        self.git("tag", "v2.0.0-rc.1")
        self.publish("unreleased main")
        self.assertIn("v1.10.0", self.update(command="review"))
        self.assertEqual(self.git("rev-parse", "HEAD", cwd=self.app), stable)
        self.assertIn("up to date", self.update())
        pins = (self.home / ".local/share/rvim/review").glob("*/pins")
        self.assertCountEqual([file.read_text() for file in pins], ["initial", "new pins"])
        self.assertEqual(profile.read_text(), "personal pins")
        self.assertEqual(self.git("status", "--porcelain", cwd=self.project), "")

    def test_no_release_or_origin_and_invalid_usage(self):
        self.update("must be used alone", args=("--update", "--trust"))
        self.git("tag", "v3.0.0-beta")
        self.update("no stable")
        self.git("remote", "remove", "origin", cwd=self.app)
        self.update("no origin")

    def test_refuses_local_work_and_divergence(self):
        self.publish("new release")
        self.git("tag", "v1.0.0")
        local = self.app / "local"
        local.write_text("preserve")
        self.update("local changes")
        self.git("add", "local", cwd=self.app)
        self.update("local changes")
        self.git("commit", "-qm", "local work", cwd=self.app)
        self.start = self.git("rev-parse", "HEAD", cwd=self.app)
        self.update("diverged")
        self.assertEqual(local.read_text(), "preserve")

    def test_failed_install_keeps_previous_release_and_bundle(self):
        (self.origin / "libexec/install.sh").write_text(INSTALL.replace('touch "$REVIEW_SITE/.ready"', "exit 17"))
        self.publish("broken pins")
        self.git("tag", "v1.0.0")
        self.update("exit 17")
        ready = (self.home / ".local/share/rvim/review").glob("*/.ready")
        self.assertEqual([file.with_name("pins").read_text() for file in ready], ["initial"])
        self.assertEqual(self.git("status", "--porcelain", cwd=self.app), "")


if __name__ == "__main__":
    unittest.main()
