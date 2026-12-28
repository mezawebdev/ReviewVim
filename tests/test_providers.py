"""Exercise the remote dispatch and REST contracts without contacting a service."""

import base64
import os
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "libexec"))
from remote import ReviewError
from resolve import resolve

HEAD, BASE = "a" * 40, "b" * 40
LAB = "https://gitlab.com/api/v4/projects/team%2Fsub%2Fapp"
AZURE = "https://dev.azure.com/org/My%20Team/_apis/git/repositories/App"


class Providers(unittest.TestCase):
    def setUp(self):
        env = patch.dict(os.environ, {"REVIEW_GITLAB_HOST": "gitlab.com", "GITLAB_TOKEN": "testing",
                                      "AZURE_DEVOPS_EXT_PAT": "testing"})
        env.start()
        self.addCleanup(env.stop)
        api = patch("providers.get")
        self.get = api.start()
        self.addCleanup(api.stop)
        self.mr = {"iid": 5, "source_project_id": 123, "source_branch": "feat/cart",
                   "target_branch": "release/v1", "sha": HEAD, "state": "opened"}
        self.pr = {"pullRequestId": 7, "repository": {"id": "repo-id"}, "sourceRefName": "refs/heads/feat/cart",
                   "targetRefName": "refs/heads/stable", "status": "active"}

    def test_github_dispatch(self):
        pull = {"number": 8, "head": {"ref": "topic", "sha": HEAD},
                "base": {"ref": "trunk", "sha": BASE, "repo": {"full_name": "team/app"}}}
        with patch("resolve.run", return_value="git@github.com:team/app.git"), \
             patch("github.api", return_value=pull) as api:
            for arg in ("8", "team/app#8", "https://github.com/team/app/pull/8"):
                r = resolve(arg, "")
                self.assertEqual((r.provider, r.head, r.base), ("github", HEAD, BASE))
                api.assert_called_with("team/app/pulls/8")

    def test_gitlab_merge_request(self):
        self.get.side_effect = [self.mr, {"commit": {"id": BASE}}]
        r = resolve("https://gitlab.com/team/sub/app/-/merge_requests/5/diffs?x=3", "")
        self.assertEqual((r.ref, r.head, r.target, r.base), ("feat/cart", HEAD, "release/v1", BASE))
        self.assertEqual(r.head_ref, "refs/merge-requests/5/head")
        self.assertEqual(r.url, "https://gitlab.com/team/sub/app.git")
        self.assertEqual([call.args[0] for call in self.get.call_args_list],
                         [LAB + "/merge_requests/5", LAB + "/repository/branches/release%2Fv1"])
        self.assertEqual(self.get.call_args.args[1], {"PRIVATE-TOKEN": "testing"})
        self.assertEqual(r.auth, "Basic " + base64.b64encode(b"oauth2:testing").decode())
        self.assertNotIn(r.auth, repr(r))

    def test_anonymous_gitlab(self):
        self.get.side_effect = [self.mr, {"commit": {"id": BASE}}]
        with patch.dict(os.environ, {"GITLAB_TOKEN": ""}):
            r = resolve("team/sub/app!5", "")
        self.assertTrue(all(call.args[1] == {} for call in self.get.call_args_list))
        self.assertEqual(r.auth, "")

    def test_gitlab_fork_branch(self):
        meta = {"id": 123, "forked_from_project": {"path_with_namespace": "team/sub/app"}}
        self.get.side_effect = [meta, [dict(self.mr, source_project_id=999)], [self.mr],
                                self.mr, {"commit": {"id": BASE}}]
        r = resolve("https://gitlab.com/fork/app/-/tree/feat%2Fcart", "")
        self.assertEqual((r.repo, r.number), ("gitlab.com/team/sub/app", 5))
        self.assertEqual(self.get.call_args_list[2].kwargs["source_branch"], "feat/cart")

    def test_gitlab_default_and_ambiguity(self):
        link = "gitlab.com/team/sub/app/-/tree/feat/cart"
        meta = {"id": 123, "default_branch": "main"}
        self.get.side_effect = [meta, [], {"commit": {"id": HEAD}}, {"commit": {"id": BASE}}]
        self.assertEqual(resolve(link, "").target, "main")
        self.get.side_effect = [meta, [self.mr, dict(self.mr, iid=6)]]
        with self.assertRaisesRegex(ReviewError, "multiple"):
            resolve(link, "")

    def test_gitlab_ssh_shorthand_and_self_hosted(self):
        with patch.dict(os.environ, {"REVIEW_GITLAB_HOST": "code.example"}), \
             patch("resolve.run", return_value="git@code.example:team/app.git"):
            for link in ["5", "team/app!5", "https://code.example/team/app/-/merge_requests/5"]:
                self.get.side_effect = [self.mr, {"commit": {"id": BASE}}]
                r = resolve(link, "origin/main")
                self.assertEqual((r.url, r.target), ("https://code.example/team/app.git", "main"))

    def azure_tip(self, ref, sha):
        return {"value": [{"name": "refs/heads/" + ref + "-extra", "objectId": "c" * 40},
                          {"name": "refs/heads/" + ref, "objectId": sha}]}

    def test_azure_pull_request_from_fork(self):
        fork = {"repository": {"project": {"name": "Other Team"}, "name": "Copy"}}
        self.get.side_effect = [dict(self.pr, forkSource=fork), self.azure_tip("feat/cart", HEAD),
                                self.azure_tip("stable", BASE)]
        r = resolve("https://dev.azure.com/org/My%20Team/_git/App/pullrequest/7?_a=files", "")
        self.assertEqual((r.head, r.base, r.target), (HEAD, BASE, "stable"))
        self.assertEqual(r.source_url, "https://dev.azure.com/org/Other%20Team/_git/Copy")
        self.assertEqual(self.get.call_args_list[0].args[0], AZURE + "/pullrequests/7")
        self.assertEqual(self.get.call_args_list[2].kwargs, {"api-version": "7.1", "filter": "heads/stable"})
        self.assertEqual(r.auth, "Basic " + base64.b64encode(b"rvim:testing").decode())
        self.assertTrue(all(call.args[1] == {"Authorization": r.auth} for call in self.get.call_args_list))
        self.assertNotIn(r.auth, repr(r))

    def test_azure_cli_auth(self):
        self.get.side_effect = [self.pr, self.azure_tip("feat/cart", HEAD), self.azure_tip("stable", BASE)]
        with patch.dict(os.environ, {"AZURE_DEVOPS_EXT_PAT": ""}), \
             patch("providers.shutil.which", return_value="/usr/bin/az"), \
             patch("providers.run", return_value="test-access") as az:
            r = resolve("https://dev.azure.com/org/team/_git/app/pullrequest/7", "")
        self.assertEqual(az.call_args.args, ("az", "account", "get-access-token", "--resource",
                                             "499b84ac-1321-427f-aa17-267ca6975798", "--query", "accessToken",
                                             "-o", "tsv"))
        self.assertEqual(r.auth, "Bearer test-access")
        self.assertTrue(all(call.args[1] == {"Authorization": r.auth} for call in self.get.call_args_list))

    def test_azure_without_credentials(self):
        with patch.dict(os.environ, {"AZURE_DEVOPS_EXT_PAT": ""}), patch("providers.shutil.which", return_value=None):
            with self.assertRaisesRegex(ReviewError, "az login or AZURE_DEVOPS_EXT_PAT"):
                resolve("https://dev.azure.com/org/team/_git/app/pullrequest/7", "")
        self.get.assert_not_called()

    def test_azure_branch_and_legacy_link(self):
        self.get.side_effect = [{"id": "repo-id"}, {"value": [self.pr]}, self.pr,
                                self.azure_tip("feat/cart", HEAD), self.azure_tip("stable", BASE)]
        r = resolve("https://org.visualstudio.com/My%20Team/_git/App?version=GBfeat%2Fcart", "")
        self.assertEqual((r.repo, r.number), ("org/My Team/App", 7))
        self.assertEqual(self.get.call_args_list[1].kwargs["searchCriteria.sourceRefName"], "refs/heads/feat/cart")

    def test_azure_defaults_and_overrides(self):
        with patch("resolve.run", return_value="git@ssh.dev.azure.com:v3/org/My%20Team/App"):
            meta = {"id": "repo-id", "defaultBranch": "refs/heads/main"}
            for base in ["", "refs/heads/dev"]:
                expected = "dev" if base else "main"
                self.get.side_effect = [meta] + ([] if base else [{"value": []}]) + [
                    self.azure_tip("feat/cart", HEAD), self.azure_tip(expected, BASE)]
                r = resolve("branch:feat/cart", base)
                self.assertEqual((r.ref, r.target, r.url), ("feat/cart", expected, "https://dev.azure.com/org/My%20Team/_git/App"))

    def test_historical_tips(self):
        self.get.side_effect = [dict(self.pr, status="completed", lastMergeSourceCommit={"commitId": HEAD},
                                     lastMergeTargetCommit={"commitId": BASE}),
                                dict(self.mr, state="merged", diff_refs={"start_sha": BASE})]
        for link in ["https://dev.azure.com/org/team/_git/app/pullrequest/7", "team/app!5"]:
            r = resolve(link, "")
            self.assertEqual((r.head, r.base, r.head_ref), (HEAD, BASE, ""))

    def test_bad_links_rejected_before_network(self):
        for bad in ["https://dev.azure.com.example/org/team/_git/app/pullrequest/7",
                    "https://gitlab.com/team/%2e%2e/-/merge_requests/5",
                    "https://evil@gitlab.com/team/app/-/merge_requests/5",
                    "https://dev.azure.com/org/team/_git/%2Ftmp/pullrequest/7",
                    "https://gitlab.com/team/app/-/tree/bad..branch"]:
            with self.assertRaises(ReviewError, msg=bad):
                resolve(bad, "")
        self.get.assert_not_called()


if __name__ == "__main__":
    unittest.main()
