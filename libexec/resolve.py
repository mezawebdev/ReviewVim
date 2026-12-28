"""Dispatch remote URLs or origin-relative inputs without importing checkout code."""

import os
from pathlib import Path
import re
import sys
from urllib.parse import parse_qs, quote, unquote, urlsplit

sys.path.insert(0, str(Path(__file__).resolve().parent))
import github
from providers import Azure, GitLab, azure_repo, project
from remote import Review, ReviewError, branch, checkout, run


def gitlab_host():
    host = os.environ.get("REVIEW_GITLAB_HOST", "gitlab.com").lower()
    if not re.fullmatch(r"[a-z0-9.-]+(?::[0-9]+)?", host) or host in (".", "..", "github.com", "dev.azure.com"):
        raise ReviewError("invalid REVIEW_GITLAB_HOST")
    return host


def origin():
    url = run("git", "config", "--local", "--get", "remote.origin.url",
              error="no origin here; use a full review URL")
    ssh = re.fullmatch(r"(?:ssh://)?git@([^/:]+)[:/](.+)", url)
    if ssh:
        host, path = ssh.groups()
        if host == "ssh.dev.azure.com" and path.startswith("v3/"):
            org, team, repo = path[3:].split("/")
            return "dev.azure.com", [org, team, "_git", repo]
        url = f"https://{host}/{path}"
    parsed = urlsplit(url)
    if parsed.scheme != "https" or not parsed.hostname:
        raise ReviewError("unsupported origin; use a full review URL")
    parts = parsed.path.strip("/").split("/")
    if "_git" not in parts:
        parts[-1] = re.sub(r"\.git$", "", parts[-1])
    return parsed.netloc.split("@")[-1].lower(), parts


def resolve(source, override):
    target = branch(re.sub(r"^(origin/|refs/heads/)", "", override)) if override else None
    number, ref = None, None
    relative = source.startswith("branch:") or re.fullmatch(r"#?[1-9][0-9]*", source)
    shorthand = re.fullmatch(r"([\w./-]+)!([1-9][0-9]*)", source)
    if relative:
        host, parts = origin()
        if source.startswith("branch:"):
            ref = branch(source[7:])
        else:
            number = int(source.lstrip("#"))
    elif shorthand:
        host, parts = gitlab_host(), shorthand[1].split("/")
        number = int(shorthand[2])
    elif re.fullmatch(r"[\w.-]+/[\w.-]+#[1-9][0-9]*", source):
        host = "github.com"
    else:
        url = urlsplit(source if "://" in source else "https://" + source)
        if url.scheme != "https" or url.username is not None:
            raise ReviewError("use an HTTPS link without credentials")
        host, parts = url.netloc.lower(), url.path.strip("/").split("/")
    if host == "github.com":
        if relative:
            repo = github.repository("/".join(parts))
            source = f"{repo}#{number}" if number else f"https://github.com/{repo}/tree/{quote(ref)}"
        repo, number, ref, head, base_name, base = github.resolve(source, override)
        return Review("github", repo, number, ref, head, base_name, base, f"https://github.com/{repo}.git")

    parts = [unquote(part, errors="strict") for part in parts]
    if host == gitlab_host():
        if not relative and not shorthand:
            if "-" not in parts:
                raise ReviewError("expected a GitLab merge request or branch URL")
            i = parts.index("-")
            tail, parts = parts[i + 1:], parts[:i]
            if len(tail) >= 2 and tail[0] == "merge_requests" and re.fullmatch("[1-9][0-9]*", tail[1]):
                number = int(tail[1])
            elif len(tail) >= 2 and tail[0] == "tree":
                ref = branch("/".join(tail[1:]))
            else:
                raise ReviewError("expected a GitLab merge request or branch URL")
        return GitLab(host).resolve(project("/".join(parts)), number, ref, target)

    legacy = re.fullmatch(r"([a-z0-9-]+)\.visualstudio\.com", host)
    if legacy:
        parts = [legacy[1]] + parts[int(parts[0] == "DefaultCollection"):]
    if host == "dev.azure.com" or legacy:
        if len(parts) < 4 or parts[2] != "_git":
            raise ReviewError("expected an Azure Repos _git link")
        repo = azure_repo(parts[0], parts[1], parts[3])
        if not relative:
            version = parse_qs(url.query).get("version", [""])[0]
            if len(parts) >= 6 and parts[4] == "pullrequest" and re.fullmatch("[1-9][0-9]*", parts[5]):
                number = int(parts[5])
            elif len(parts) == 4 and version.startswith("GB"):
                ref = branch(version[2:])
            else:
                raise ReviewError("expected an Azure PR link or branch URL with ?version=GBbranch")
        return Azure().resolve(repo, number, ref, target)
    raise ReviewError("expected GitHub, Azure Repos or a configured GitLab host")


def prepare(source, override):
    review = resolve(source, override)
    symbol = "!" if review.provider == "gitlab" else "#"
    name = review.repo + (f"{symbol}{review.number}" if review.number else "")
    print(f"rvim: {name}  {review.ref} → {review.target}", file=sys.stderr)
    root = checkout(review)
    fields = [str(root), name, review.ref, review.target, review.base, review.head]
    if any(re.search(r"[\t\r\n]", field) for field in fields):
        raise ReviewError("unsupported path or branch name")
    print("\t".join(fields))


if __name__ == "__main__":
    os.umask(0o077)
    try:
        prepare(*sys.argv[1:])
    except (ReviewError, OSError, ValueError, KeyError, TypeError, AttributeError) as exc:
        sys.exit(f"rvim: {exc}")
