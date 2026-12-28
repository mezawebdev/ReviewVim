"""Common review handoff and isolated, provider-specific Git caches."""

from __future__ import annotations

from dataclasses import dataclass, field
import os
from pathlib import Path
import re
import subprocess
import sys


@dataclass
class Review:
    provider: str
    repo: str
    number: int | None
    ref: str
    head: str
    target: str
    base: str
    url: str
    source_url: str = ""
    head_ref: str = ""
    base_ref: str = ""
    auth: str = field(default="", repr=False)


class ReviewError(Exception):
    pass


def run(*args, cwd=None, env=None, error=None):
    result = subprocess.run(args, cwd=cwd, env=env, stdout=subprocess.PIPE, text=True)
    if result.returncode:
        raise ReviewError(error or f"{args[0]} failed; check repository access")
    return result.stdout.rstrip("\n")


def branch(value):
    if not value or value.startswith("-") or subprocess.run(
        ["git", "check-ref-format", "refs/heads/" + value]
    ).returncode:
        raise ReviewError("invalid branch name")
    return value


def checkout(review):
    provider, repo, number = review.provider, review.repo, review.number
    head, base = review.head, review.base
    if not all(re.fullmatch("[0-9a-f]{40}", sha) for sha in (head, base)):
        raise ReviewError("provider did not return valid commit IDs")
    home = Path.home()
    cache = home / ".cache/review.nvim" / provider / repo / ".git"
    worktrees = home / "Worktrees"
    worktrees.mkdir(exist_ok=True)
    cache.mkdir(parents=True, exist_ok=True)
    # No inherited Git directory, credentials in URLs, checkout hooks, global
    # smudge filters, templates or automatic submodule initialization.
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env.pop("GITLAB_TOKEN", None)
    env.pop("AZURE_DEVOPS_EXT_PAT", None)
    env.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1", GIT_TERMINAL_PROMPT="0")

    def git(*args, cwd=cache, error=None, config=env):
        return run("git", "-c", "core.hooksPath=" + os.devnull, "-c", "core.fsmonitor=false",
                   "-c", "submodule.recurse=false", *args, env=config, cwd=cwd, error=error)

    if not (cache / "HEAD").exists():
        git("init", "--quiet", "--bare", "--template=")
        git("remote", "add", "origin", review.url)
    # A fork can require two fetches. Keep only verified object IDs in the
    # persistent cache. Authentication applies to this invocation alone.
    known = set(git("for-each-ref", "--format=%(objectname)", "refs/review/").splitlines())
    fetches = {}
    for sha, url, ref in [(head, review.source_url or review.url, review.head_ref),
                          (base, review.url, review.base_ref)]:
        if sha not in known:
            fetches.setdefault(url, {})[sha] = ref or sha
            known.add(sha)
    for url, refs in fetches.items():
        print(f"rvim: fetching {provider} commits…", file=sys.stderr)
        options = ["-c", "http.followRedirects=false"]
        fetch_env = env.copy()
        if provider == "github":
            options.extend(["-c", "credential.helper=!gh auth git-credential"])
        elif review.auth:
            fetch_env.update(GIT_CONFIG_COUNT="1", GIT_CONFIG_KEY_0="http.extraHeader",
                             GIT_CONFIG_VALUE_0="Authorization: " + review.auth)
        git(*options, "fetch", "--quiet", "--no-tags", "--no-recurse-submodules",
            "--no-write-fetch-head", url, *refs.values(), config=fetch_env)
        for sha in refs:
            git("cat-file", "-e", sha + "^{commit}", error="remote revision changed during fetch; reopen the review")
            git("update-ref", "refs/review/" + sha, sha)
    git("merge-base", base, head, error="the remote revisions have no common ancestor")
    label = ("mr" if provider == "gitlab" else "pr") + f"-{number}" if number else "branch"
    slug = re.sub(r"[^A-Za-z0-9_.-]+", "-", repo)[:120]
    prefix = "" if provider == "github" else provider + "-"
    name = f"review-{prefix}{slug}-{label}-{head[:12]}"
    registered = {}
    for record in git("worktree", "list", "--porcelain", "-z").split("\0\0"):
        fields = record.split("\0")
        if fields[0].startswith("worktree "):
            registered[Path(fields[0][9:])] = fields[1:]
    path = worktrees / name
    suffix = 1
    while os.path.lexists(path) or path in registered:
        fields = registered.get(path, ())
        if ("detached" in fields and f"HEAD {head}" in fields and not path.is_symlink()
                and (path / ".git").is_file() and git("rev-parse", "--path-format=absolute", "--git-common-dir", cwd=path) == str(cache)
                and not git("status", "--porcelain", "--untracked-files=normal", cwd=path)):
            return path
        suffix += 1
        path = worktrees / f"{name}-{suffix}"
    git("worktree", "add", "--quiet", "--detach", str(path), head)
    return path
