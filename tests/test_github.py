"""Offline GitHub adapter checks: simulated API, real Git objects and worktrees."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "libexec"))
import github


class GitHubTests(unittest.TestCase):
    def test_fork_link_uses_parent_pr_target(self):
        repo = {"full_name": "fork/app", "default_branch": "main", "parent": {"full_name": "team/app"}}
        pull = {
            "number": 52,
            "head": {"ref": "feature/cart", "repo": repo, "sha": "a" * 40},
            "base": {"ref": "release", "repo": repo["parent"], "sha": "b" * 40},
        }
        responses = {"fork/app": repo, "fork/app/pulls": [], "team/app/pulls": [pull], "team/app/pulls/52": pull}
        with patch.object(github, "api", side_effect=lambda path, **kw: responses[path]):
            expected = ("team/app", 52, "feature/cart", "a" * 40, "release", "b" * 40)
            self.assertEqual(github.resolve("https://github.com/team/app/pull/52/files#diff-1", ""), expected)
            link = "https://github.com/fork/app/tree/feature%2Fcart?tab=readme"
            self.assertEqual(github.resolve(link, ""), expected)
            responses["team/app/pulls"].append(dict(pull, number=53))
            with self.assertRaisesRegex(github.ReviewError, "multiple open PRs"):
                github.resolve(link, "")

    def test_branch_without_pr_and_explicit_target(self):
        responses = {
            "team/app": {"full_name": "team/app", "default_branch": "trunk"},
            "team/app/pulls": [],
            "team/app/git/ref/heads/feature/a": {"object": {"sha": "a" * 40}},
            "team/app/git/ref/heads/trunk": {"object": {"sha": "b" * 40}},
            "team/app/git/ref/heads/release": {"object": {"sha": "c" * 40}},
        }
        with patch.object(github, "api", side_effect=lambda path, **kw: responses[path]):
            link = "https://github.com/team/app/tree/feature/a"
            self.assertEqual(github.resolve(link, "")[-2:], ("trunk", "b" * 40))
            self.assertEqual(github.resolve(link, "origin/release")[-2:], ("release", "c" * 40))
        for bad in ("https://github.com.example/team/app/pull/1", "team/..#1", "github.com/team/app/tree/a/../b"):
            with self.assertRaises(github.ReviewError):
                github.parse(bad)

    def test_cached_review_preserves_changes(self):
        root = Path.home() / "Worktrees"
        root.mkdir(exist_ok=True)
        with tempfile.TemporaryDirectory(dir=root, prefix="review-test-") as tmp, patch.dict(os.environ, {
            "HOME": tmp, "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1",
        }):
            home = Path(tmp)
            source = home / "fixture"
            cache = home / ".cache/review.nvim/github/team/app/.git"

            def git(*args, cwd=source):
                return subprocess.check_output(["git", *args], cwd=cwd, text=True).strip()

            source.mkdir()
            git("init", "-q", "-b", "release", "--template=")
            git("config", "user.name", "Review fixture")
            git("config", "user.email", "fixture@example.invalid")
            git("remote", "add", "origin", "git@github.com:team/app.git")
            (source / "file").write_text("base\n")
            git("add", "file")
            git("commit", "-qm", "base")
            base = git("rev-parse", "HEAD")
            (source / "file").write_text("proposed\n")
            git("commit", "-qam", "change")
            head = git("rev-parse", "HEAD")
            (source / "file").write_text("personal edits\n")
            with patch.object(github, "run", side_effect=lambda *a, **kw: git(*a[1:])):
                self.assertEqual(github.parse("52"), ("team/app", 52, None))

            # Redirect this cache's GitHub fetch to a local git repository.
            git("init", "-q", "--bare", "--template=", str(cache))
            git("config", f"url.{source.as_uri()}.insteadOf", "https://github.com/team/app.git", cwd=cache)
            hook = cache / "hooks/post-checkout"
            hook.parent.mkdir()
            hook.write_text("#!/bin/sh\nexit 1\n")
            hook.chmod(0o755)
            args = ("team/app", 52, head, base)
            first = github.checkout(*args)
            self.assertEqual(git("rev-parse", "HEAD", cwd=first), head)
            self.assertEqual(github.checkout(*args), first)
            (first / "file").write_text("keep this\n")
            second = github.checkout(*args)
            self.assertNotEqual(first, second)
            self.assertEqual((first / "file").read_text(), "keep this\n")
            self.assertEqual((second / "file").read_text(), "proposed\n")
            self.assertEqual((source / "file").read_text(), "personal edits\n")


if __name__ == "__main__":
    unittest.main()
