"""Read-only GitLab and Azure Repos adapters. Never follow credentialed redirects."""

import base64
import json
import os
import re
import shutil
from urllib.error import HTTPError
from urllib.parse import quote, urlencode
from urllib.request import HTTPRedirectHandler, Request, build_opener

from remote import Review, ReviewError, branch, run


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def get(url, headers, **params):
    if params:
        url += "?" + urlencode(params)
    request = Request(url, headers={"Accept": "application/json", **headers})
    try:
        with build_opener(NoRedirect).open(request, timeout=30) as response:
            return json.load(response)
    except HTTPError as exc:
        raise ReviewError(f"{request.host} returned HTTP {exc.code}; check the link and repository access") from None
    except json.JSONDecodeError:
        raise ReviewError(f"{request.host} did not return JSON; check authentication") from None


def basic(user, token):
    return "Basic " + base64.b64encode(f"{user}:{token}".encode()).decode()


def component(value):
    if not value or value in (".", "..") or re.search(r"[/\\\x00-\x1f\x7f]", value):
        raise ReviewError("invalid repository path")
    return value


def project(value):
    parts = value.split("/")
    if len(parts) < 2 or not all(re.fullmatch(r"[\w.-]+", component(p)) for p in parts):
        raise ReviewError("invalid GitLab project")
    return value


def single(matches):
    if len(matches) > 1:
        raise ReviewError("multiple open requests; use a specific link or --base")
    return matches[0] if matches else None


def different(ref, target):
    if ref == target:
        raise ReviewError("source and target are the same branch; specify a different --base")


class GitLab:
    def __init__(self, host):
        self.host = host
        token = os.environ.get("GITLAB_TOKEN")
        self.headers = {"PRIVATE-TOKEN": token} if token else {}
        self.auth = basic("oauth2", token) if token else ""

    def api(self, repo, path="", **params):
        url = f"https://{self.host}/api/v4/projects/{quote(project(repo), safe='')}"
        return get(url + path, self.headers, **params)

    def tip(self, repo, ref):
        return self.api(repo, "/repository/branches/" + quote(ref, safe=""))["commit"]["id"]

    def find(self, repo, ref, metadata):
        candidates = [repo]
        if metadata.get("forked_from_project"):
            candidates.append(project(metadata["forked_from_project"]["path_with_namespace"]))
        matches = []
        for target in candidates:
            page = 1
            while True:
                rows = self.api(target, "/merge_requests", state="opened", source_branch=ref,
                                per_page=100, page=page)
                for row in rows:
                    if row["source_project_id"] == metadata["id"] and row["source_branch"] == ref:
                        matches.append((target, int(row["iid"])))
                if len(rows) < 100:
                    break
                page += 1
        return single(matches)

    def resolve(self, repo, number, ref, override):
        repo = project(repo)
        if not number:
            metadata = self.api(repo)
            match = None if override else self.find(repo, ref, metadata)
            if match:
                repo, number = match
        if number:
            mr = self.api(repo, f"/merge_requests/{number}")
            ref = branch(mr["source_branch"])
            target = override or branch(mr["target_branch"])
            head = mr["sha"]
            prior = (mr.get("diff_refs") or {}).get("start_sha")
            historical = mr.get("state") in ("merged", "closed")
            base = prior if historical and prior and not override else self.tip(repo, target)
            head_ref = "" if historical else f"refs/merge-requests/{number}/head"
            base_ref = "" if historical and not override else "refs/heads/" + target
        else:
            target = override or branch(metadata["default_branch"])
            different(ref, target)
            head, base = self.tip(repo, ref), self.tip(repo, target)
            head_ref, base_ref = "refs/heads/" + ref, "refs/heads/" + target
        return Review("gitlab", f"{self.host}/{repo}", number, ref, head, target, base,
                      f"https://{self.host}/{quote(repo)}.git", head_ref=head_ref,
                      base_ref=base_ref, auth=self.auth)


def azure_repo(org, team, name):
    return "/".join(component(part) for part in (org, team, name))


def azure_url(repo, api=False):
    org, team, name = [quote(component(part), safe="") for part in repo.split("/")]
    route = "_apis/git/repositories" if api else "_git"
    return f"https://dev.azure.com/{org}/{team}/{route}/{name}"


def azure_branch(value):
    if not value.startswith("refs/heads/"):
        raise ReviewError("expected an Azure Repos branch")
    return branch(value[11:])


class Azure:
    def __init__(self):
        token = os.environ.get("AZURE_DEVOPS_EXT_PAT")
        if token:
            self.auth = basic("rvim", token)
        elif shutil.which("az"):
            token = run("az", "account", "get-access-token", "--resource",
                        "499b84ac-1321-427f-aa17-267ca6975798", "--query", "accessToken", "-o", "tsv",
                        error="Azure DevOps needs az login or AZURE_DEVOPS_EXT_PAT")
            self.auth = "Bearer " + token
        else:
            raise ReviewError("Azure DevOps needs az login or AZURE_DEVOPS_EXT_PAT")

    def api(self, repo, path="", **params):
        return get(azure_url(repo, True) + path, {"Authorization": self.auth},
                   **{"api-version": "7.1", **params})

    def tip(self, repo, ref):
        rows = self.api(repo, "/refs", filter="heads/" + ref)["value"]
        for row in rows:
            if row["name"] == "refs/heads/" + ref:
                return row["objectId"]
        raise ReviewError(f"unknown Azure Repos branch: {ref}")

    def related(self, repo, other):
        return azure_repo(repo.split("/")[0], other["project"]["name"], other["name"])

    def find(self, repo, ref, metadata):
        candidates = [repo]
        if metadata.get("parentRepository"):
            candidates.append(self.related(repo, metadata["parentRepository"]))
        matches = []
        for target in candidates:
            rows = self.api(target, "/pullrequests", **{
                "searchCriteria.status": "active", "searchCriteria.sourceRefName": "refs/heads/" + ref,
                "searchCriteria.sourceRepositoryId": metadata["id"], "$top": 2,
            })["value"]
            for row in rows:
                source = (row.get("forkSource") or {}).get("repository") or row["repository"]
                if source["id"] == metadata["id"] and row["sourceRefName"] == "refs/heads/" + ref:
                    matches.append((target, int(row["pullRequestId"])))
        return single(matches)

    def resolve(self, repo, number, ref, override):
        if not number:
            metadata = self.api(repo)
            match = None if override else self.find(repo, ref, metadata)
            if match:
                repo, number = match
        source = repo
        historical = False
        if number:
            pr = self.api(repo, f"/pullrequests/{number}")
            ref = azure_branch(pr["sourceRefName"])
            target = override or azure_branch(pr["targetRefName"])
            if pr.get("forkSource"):
                source = self.related(repo, pr["forkSource"]["repository"])
            historical = pr.get("status") in ("completed", "abandoned")
        else:
            target = override or azure_branch(metadata["defaultBranch"])
            different(ref, target)
        head = pr["lastMergeSourceCommit"]["commitId"] if historical else self.tip(source, ref)
        base = pr["lastMergeTargetCommit"]["commitId"] if historical and not override else self.tip(repo, target)
        return Review("azure", repo, number, ref, head, target, base, azure_url(repo),
                      source_url=azure_url(source), head_ref="" if historical else "refs/heads/" + ref,
                      base_ref="" if historical and not override else "refs/heads/" + target, auth=self.auth)
