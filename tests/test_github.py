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
from remote import Review, checkout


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
            review = Review("github", "team/app", 52, "topic", head, "release", base, "https://github.com/team/app.git")
            first = checkout(review)
            self.assertEqual(git("rev-parse", "HEAD", cwd=first), head)
            self.assertEqual(checkout(review), first)
            (first / "file").write_text("keep this\n")
            second = checkout(review)
            self.assertNotEqual(first, second)
            self.assertEqual((first / "file").read_text(), "keep this\n")
            self.assertEqual((second / "file").read_text(), "proposed\n")
            self.assertEqual((source / "file").read_text(), "personal edits\n")

            # Simulate the two different fetch routes with real refs. No token
            # or provider URL is needed outside these temporary Git configs.
            git("update-ref", "refs/merge-requests/5/head", head)
            git("branch", "target", base)
            git("branch", "feature", head)
            for provider in ("gitlab", "azure"):
                with self.subTest(provider=provider):
                    url = f"https://{provider}.example/team/app"
                    fork = f"https://{provider}.example/fork/app" if provider == "azure" else ""
                    ref = "refs/heads/feature" if fork else "refs/merge-requests/5/head"
                    remote = Review(provider, "team/app", 5, "feature", head, "target", base, url,
                                    fork, ref, "refs/heads/target", "Basic dummy")
                    bucket = home / ".cache/review.nvim" / provider / "team/app/.git"
                    git("init", "-q", "--bare", "--template=", str(bucket))
                    git("config", f"url.{source.as_uri()}.insteadOf", f"https://{provider}.example/team/app", cwd=bucket)
                    if fork:
                        git("config", "--add", f"url.{source.as_uri()}.insteadOf", fork, cwd=bucket)
                    tree = checkout(remote)
                    self.assertEqual(git("rev-parse", "HEAD", cwd=tree), head)
                    self.assertEqual(checkout(remote), tree)
                    self.assertNotIn("dummy", (bucket / "config").read_text())


if __name__ == "__main__":
    unittest.main()
