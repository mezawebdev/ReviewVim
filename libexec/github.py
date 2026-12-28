"""Resolve GitHub inputs on the host. Only checkout paths, refs and IDs cross into rvim."""

import json
import re
from urllib.parse import quote, unquote, urlencode, urlsplit

from remote import ReviewError, branch, run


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
