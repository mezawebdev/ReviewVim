"""Install stable releases from the distribution's own Git remote."""

import fcntl
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


APP = Path(__file__).resolve().parents[1]
GIT = ["git", "--no-replace-objects", "-c", "core.hooksPath=" + os.devnull,
       "-c", "core.fsmonitor=false", "-c", "submodule.recurse=false"]


class UpdateError(Exception):
    pass


def git(*args):
    return subprocess.check_output([*GIT, *args], text=True).strip()


def checkout():
    branch = git("branch", "--show-current")
    if branch and branch != "main":
        raise UpdateError(f"Review Vim is on {branch}; switch {APP} to main before updating")
    if git("status", "--porcelain", "--untracked-files=normal"):
        raise UpdateError(f"local changes in {APP}; commit or move them before updating")
    return branch, git("rev-parse", "--verify", "HEAD")


def latest():
    releases = {}
    for line in git("ls-remote", "--tags", "--refs", "origin", "v*").splitlines():
        oid, ref = line.split("\t")
        match = re.fullmatch(r"refs/tags/v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)", ref)
        if match:
            releases[tuple(map(int, match.groups()))] = (oid, ref)
    if not releases:
        raise UpdateError("no stable Review Vim releases on origin yet (expected a vX.Y.Z tag)")

    oid, ref = releases[max(releases)]
    # Fetch only this tag. Never force a moved tag or trust a local-only tag.
    git("fetch", "--quiet", "--no-tags", "--no-prune", "--no-write-fetch-head",
        "--refmap=", "origin", f"{ref}:{ref}")
    if git("rev-parse", "--verify", ref) != oid:
        raise UpdateError("release tag changed while fetching; retry the update")
    return ref.split("/")[-1], git("rev-parse", "--verify", f"{oid}^{{commit}}")


def prepare(commit):
    # Build from the release's installer and lockfiles, before changing HEAD.
    # Its bundle path is independent of the temporary source directory.
    with tempfile.TemporaryDirectory(prefix="rvim-update-") as directory:
        stage = Path(directory)
        archive = subprocess.check_output([*GIT, "archive", "--format=tar", commit, "bin", "libexec", "nvim"])
        subprocess.run(["tar", "-xf", "-"], cwd=stage, input=archive, check=True)
        if not os.access(stage / "bin/rvim", os.X_OK) or not (stage / "nvim/init.lua").is_file():
            raise UpdateError("release is missing the launcher or Neovim entry point")
        subprocess.run(["sh", "libexec/install.sh", "--if-missing"], cwd=stage, check=True)


def update():
    before = checkout()
    print("rvim: checking Review Vim releases…", flush=True)
    tag, commit = latest()
    if before[1] == commit:
        subprocess.run(["sh", "libexec/install.sh", "--if-missing"], check=True)
        print(f"rvim: Review Vim is up to date ({tag})")
        return
    if subprocess.run([*GIT, "merge-base", "--is-ancestor", before[1], commit]).returncode:
        raise UpdateError(f"{APP} is ahead of or diverged from {tag}; refusing to reset local history")

    print(f"rvim: preparing {tag} ({commit[:12]})…", flush=True)
    prepare(commit)
    if checkout() != before:
        raise UpdateError("Review Vim checkout changed during installation; retry the update")
    git("merge", "--quiet", "--ff-only", "--no-autostash", "--no-overwrite-ignore", commit)
    print(f"rvim: updated Review Vim to {tag}. Restart rvim to use it.")


def main():
    # The invoking directory might be an unrelated, untrusted repository.
    os.chdir(APP)
    for name in ("GIT_DIR", "GIT_COMMON_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY",
                 "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_CONFIG_COUNT", "GIT_CONFIG_PARAMETERS", "GIT_NAMESPACE"):
        os.environ.pop(name, None)
    if not Path(".git").exists() or Path(git("rev-parse", "--show-toplevel")).resolve() != APP:
        raise UpdateError(f"updates require a Git clone of Review Vim at {APP}")
    if "origin" not in git("remote").splitlines():
        raise UpdateError(f"no origin remote for Review Vim at {APP}; updates require a published release")
    with open(git("rev-parse", "--git-path", "rvim-update.lock"), "a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise UpdateError("another Review Vim update is already running")
        update()


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as exc:
        sys.exit(f"rvim: update failed during {exc.cmd[0]} (exit {exc.returncode})")
    except (UpdateError, OSError) as exc:
        sys.exit(f"rvim: {exc}")
