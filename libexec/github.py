"""Resolve GitHub inputs on the host. Only checkout paths, refs and IDs cross into rvim."""

import json
import os
from pathlib import Path
import re
import subprocess
import sys
from urllib.parse import quote, unquote, urlencode, urlsplit


class ReviewError(Exception):
    pass


def run(*args, cwd=None, env=None, error=None):
    result = subprocess.run(args, cwd=cwd, env=env, stdout=subprocess.PIPE, text=True)
    if result.returncode:
        raise ReviewError(error or f"{args[0]} failed; check repository access and gh auth status")
    return result.stdout.rstrip("\n")


def api(path, **params):
    query = "?" + urlencode(params) if params else ""
    return json.loads(run("gh", "api", "--hostname", "github.com", f"repos/{path}{query}"))


def repository(value):
    if not re.fullmatch(r"[a-zA-Z0-9-]+/[\w.-]+", value, re.ASCII) or value.split("/")[1] in (".", ".."):
        raise ReviewError("expected a GitHub owner/repository")
    return value


def origin():
    url = run("git", "config", "--local", "--get", "remote.origin.url",
              error="no GitHub origin here; use a full link or OWNER/REPO#N")
    match = re.fullmatch(r"(?:https://github\.com/|(?:ssh://)?git@github\.com[:/])([^/]+/[^/]+?)(?:\.git)?/?", url, re.I)
    if not match:
        raise ReviewError("origin is not on github.com; use a full GitHub link or OWNER/REPO#N")
    return repository(match[1])


def branch(value):
    if not value or value.startswith("-") or subprocess.run(
        ["git", "check-ref-format", "refs/heads/" + value]
    ).returncode:
        raise ReviewError("invalid GitHub branch name")
    return value


def parse(source):
    if source.startswith("branch:"):
        return origin(), None, branch(source[7:])
    shorthand = re.fullmatch(r"(?:(.+)#|#)?([1-9][0-9]*)", source)
    if shorthand:
        repo = repository(shorthand[1]) if shorthand[1] else origin()
        return repo, int(shorthand[2]), None
    url = urlsplit("https://" + source if source.startswith("github.com/") else source)
    if url.scheme == "https" and url.netloc == "github.com":
        parts = url.path.strip("/").split("/", 3)
        if len(parts) == 4:
            owner, name, kind, ref = parts
            repo = repository(f"{owner}/{name}")
            if kind == "pull" and re.fullmatch(r"[1-9][0-9]*(?:/.*)?", ref):
                return repo, int(ref.split("/")[0]), None
            if kind == "tree":
                return repo, None, branch(unquote(ref, errors="strict"))
    raise ReviewError("expected a github.com pull request or tree URL, OWNER/REPO#N, or PR number")


def find_pr(repo, ref, metadata):
    # A fork's branch may target its parent, not the fork's own default.
    candidates = [repo]
    if metadata.get("parent"):
        candidates.append(repository(metadata["parent"]["full_name"]))
    matches = []
    for target in candidates:
        pulls = api(f"{target}/pulls", state="open", head=repo.split("/")[0] + ":" + ref, per_page=100)
        for pull in pulls:
            head = pull["head"]
            if head["ref"] == ref and (head["repo"] or {}).get("full_name", "").lower() == repo.lower():
                matches.append(pull)
    if len(matches) > 1:
        choices = ", ".join(f'{p["base"]["repo"]["full_name"]}#{p["number"]} → {p["base"]["ref"]}' for p in matches)
        raise ReviewError(f"multiple open PRs: {choices}. Use a PR link or specify --base")
    return matches[0] if matches else None


def tip(repo, ref):
    return api(f"{repo}/git/ref/heads/{quote(ref, safe='/')}")["object"]["sha"]


def resolve(source, override):
    repo, number, ref = parse(source)
    target = branch(re.sub(r"^(origin/|refs/heads/)", "", override)) if override else None
    if number:
        pull = api(f"{repo}/pulls/{number}")
    else:
        metadata = api(repo)
        repo = repository(metadata["full_name"])
        pull = None if target else find_pr(repo, ref, metadata)
        if not pull:
            target = target or branch(metadata["default_branch"])
            if ref == target:
                raise ReviewError("source and target are the same branch; specify a different --base")
            return repo, None, ref, tip(repo, ref), target, tip(repo, target)
    repo = repository(pull["base"]["repo"]["full_name"])
    head = pull["head"]
    base = pull["base"]
    return (repo, int(pull["number"]), branch(head["ref"]), head["sha"],
            target or branch(base["ref"]), tip(repo, target) if target else base["sha"])


def checkout(repo, number, head, base):
    if not all(re.fullmatch("[0-9a-f]{40}", sha) for sha in (head, base)):
        raise ReviewError("GitHub did not return valid commit IDs")
    home = Path.home()
    cache = home / ".cache/review.nvim/github" / repo / ".git"
    worktrees = home / "Worktrees"
    worktrees.mkdir(exist_ok=True)
    cache.mkdir(parents=True, exist_ok=True)
    # No inherited Git directory, credentials in URLs, checkout hooks, global
    # smudge filters, templates or automatic submodule initialization.
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1", GIT_TERMINAL_PROMPT="0")

    def git(*args, cwd=cache, error=None):
        return run("git", "-c", "core.hooksPath=" + os.devnull, "-c", "core.fsmonitor=false",
                   "-c", "submodule.recurse=false", *args, env=env, cwd=cwd, error=error)

    if not (cache / "HEAD").exists():
        git("init", "--quiet", "--bare", "--template=")
        git("remote", "add", "origin", f"https://github.com/{repo}.git")
    # Fetch both immutable tips from the base repository. GitHub exposes fork
    # heads in the base's PR refs, even without direct access to the fork.
    known = set(git("for-each-ref", "--format=%(objectname)", "refs/review/").splitlines())
    refs = [f"{sha}:refs/review/{sha}" for sha in dict.fromkeys([head, base]) if sha not in known]
    if refs:
        print("rvim: fetching GitHub commits…", file=sys.stderr)
        git("-c", "credential.helper=!gh auth git-credential", "fetch", "--quiet", "--no-tags",
            "--no-recurse-submodules", "--no-write-fetch-head", f"https://github.com/{repo}.git", *refs)
    git("merge-base", base, head, error="the GitHub revisions have no common ancestor")
    label = f"pr-{number}" if number else "branch"
    name = f"review-{repo.replace('/', '-')}-{label}-{head[:12]}"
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


def prepare(source, override):
    repo, number, ref, head, target, base = resolve(source, override)
    name = f"{repo}#{number}" if number else repo
    print(f"rvim: {name}  {ref} → {target}", file=sys.stderr)
    root = checkout(repo, number, head, base)
    fields = [str(root), name, ref, target, base, head]
    if any(re.search(r"[\t\r\n]", field) for field in fields):
        raise ReviewError("unsupported path or branch name")
    print("\t".join(fields))


if __name__ == "__main__":
    os.umask(0o077)
    try:
        prepare(*sys.argv[1:])
    except (ReviewError, OSError, ValueError, KeyError, TypeError) as exc:
        sys.exit(f"rvim: {exc}")
