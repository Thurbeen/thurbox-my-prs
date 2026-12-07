import os
import importlib.machinery
import pathlib
import shutil
import subprocess
import sys
import tempfile
import types
import unittest

import mock

HERE = os.path.dirname(os.path.abspath(__file__))
HELPER = os.path.join(HERE, "..", "bin", "my-prs")
FAKES = os.path.join(HERE, "fakes")

GIT_LOCATION = ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY", "GIT_COMMON_DIR"]


def rows(out, kind):
    return [line.split("\t") for line in out.splitlines() if line.startswith(kind + "\t")]


class Helper(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp(prefix="myprs-")
        self.forge = os.path.join(self.root, "forge")
        self.bin = os.path.join(self.root, "bin")
        os.makedirs(self.bin)
        for tool in ("python3", "git"):
            os.symlink(shutil.which(tool), os.path.join(self.bin, tool))
        self.tools("gh", "glab", "az")
        mock.scenario(self.forge, "full")
        self.env = {
            "HOME": os.path.join(self.root, "home"),
            "XDG_CACHE_HOME": os.path.join(self.root, "cache"),
            "PATH": self.bin,
            "FAKE_FORGE": self.forge,
        }

    def tearDown(self):
        shutil.rmtree(self.root)

    def tools(self, *names):
        for name in names:
            os.symlink(os.path.join(FAKES, name), os.path.join(self.bin, name))

    def run_helper(self, *args, code=0):
        done = subprocess.run([sys.executable, HELPER, *args], env=self.env, capture_output=True, text=True)
        self.assertEqual(done.returncode, code, done.stderr)
        return done.stdout

    def calls(self):
        path = os.path.join(self.forge, "calls")
        return pathlib.Path(path).read_text() if os.path.exists(path) else ""

    def test_list_reads_every_logged_in_host_of_both_forges(self):
        out = self.run_helper("list")
        forges = rows(out, "forge")
        self.assertIn(["forge", "github", "github.com", "ok", "mock-user", ""], forges)
        self.assertIn(["forge", "gitlab", mock.GL_HOST, "ok", "mock-user", ""], forges)
        prs = rows(out, "pr")
        self.assertEqual(len(prs), len(mock.GH_PRS) + len(mock.GL_MRS) + len(mock.AZ_PRS))
        by_url = {r[6]: r for r in prs}
        webhook = by_url["https://github.com/acme/api/pull/412"]
        self.assertEqual(webhook[1:6], ["github", "github.com", "acme/api", "412", "fix: retry the webhook when the signature clock drifts"])
        self.assertEqual(webhook[7:11], ["0", "fail", "none", "0"])
        self.assertEqual(webhook[13], "fix-webhook-drift")
        self.assertEqual(by_url["https://github.com/acme/web/pull/1873"][9], "changes")
        self.assertEqual(by_url["https://github.com/acme/api/pull/409"][8:10], ["pass", "approved"])
        self.assertEqual(by_url["https://github.com/octo/cli/pull/88"][8:10], ["pending", "required"])
        self.assertEqual(by_url["https://github.com/acme/web/pull/1869"][10], "1")
        self.assertEqual(by_url["https://github.com/octo/cli/pull/85"][7:9], ["1", "none"])
        runner = by_url[f"https://{mock.GL_HOST}/platform/infra/-/merge_requests/231"]
        self.assertEqual(runner[1:5], ["gitlab", mock.GL_HOST, "platform/infra", "231"])
        self.assertEqual(runner[8:10], ["pass", "approved"])
        self.assertEqual(by_url[f"https://{mock.GL_HOST}/platform/infra/-/merge_requests/229"][8:10], ["pending", "required"])
        self.assertEqual(by_url[f"https://{mock.GL_HOST}/platform/docs/-/merge_requests/57"][7], "1")
        self.assertEqual(len(rows(out, "fetched")), 1)

    def test_a_missing_cli_and_a_logged_out_host_are_states_not_errors(self):
        os.remove(os.path.join(self.bin, "gh"))
        mock.scenario(self.forge, "glab-logged-out")
        out = self.run_helper("list")
        forges = rows(out, "forge")
        self.assertEqual(forges[0][:4], ["forge", "github", "-", "missing"])
        self.assertEqual(forges[1][:4], ["forge", "gitlab", mock.GL_HOST, "logged-out"])
        self.assertEqual([r for r in rows(out, "pr") if r[1] != "azure"], [])
        self.assertNotIn("graphql", self.calls())

    def test_a_failing_host_is_reported_and_the_other_forge_still_lists(self):
        os.remove(os.path.join(self.forge, "gh-github.com.json"))
        out = self.run_helper("list")
        github = rows(out, "forge")[0]
        self.assertEqual(github[:4], ["forge", "github", "github.com", "error"])
        self.assertTrue(github[5])
        self.assertEqual(len(rows(out, "pr")), len(mock.GL_MRS) + len(mock.AZ_PRS))

    def test_azure_devops_lists_my_prs_in_every_organization(self):
        out = self.run_helper("list")
        self.assertIn(["forge", "azure", "dev.azure.com", "ok", "Mock User", ""], rows(out, "forge"))
        by_url = {r[6]: r for r in rows(out, "pr") if r[1] == "azure"}
        self.assertEqual(len(by_url), len(mock.AZ_PRS))
        ledger = by_url["https://dev.azure.com/contoso/Payments/_git/ledger/pullrequest/3107"]
        self.assertEqual(ledger[1:6], ["azure", "dev.azure.com", "contoso/Payments/ledger", "3107", "fix: round the ledger totals before export"])
        self.assertEqual(ledger[7:11], ["0", "fail", "required", "0"])
        self.assertRegex(ledger[11], r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$")
        self.assertEqual(ledger[13], "ledger-rounding")
        offline = by_url["https://dev.azure.com/contoso/Mobile%20App/_git/app/pullrequest/842"]
        self.assertEqual(offline[3], "contoso/Mobile App/app")
        self.assertEqual(offline[8:10], ["pass", "approved"])
        self.assertEqual(by_url["https://dev.azure.com/fabrikam/Ops/_git/pipelines/pullrequest/57"][8:10], ["pending", "required"])
        self.assertEqual(by_url["https://dev.azure.com/contoso/Payments/_git/ledger/pullrequest/3099"][7:10], ["1", "none", "none"])
        upload = by_url["https://dev.azure.com/fabrikam/Ops/_git/pipelines/pullrequest/55"]
        self.assertEqual(upload[9:11], ["changes", "1"])

    def test_azure_devops_asks_once_per_organization_and_remembers_who_i_am(self):
        self.run_helper("list")
        first = self.calls()
        self.assertEqual(first.count("/_apis/git/pullrequests?"), len(mock.AZ_ORGS))
        self.assertEqual(first.count("/_apis/connectionData"), len(mock.AZ_ORGS))
        self.run_helper("list")
        second = self.calls()[len(first):]
        self.assertEqual(second.count("/_apis/git/pullrequests?"), len(mock.AZ_ORGS))
        self.assertEqual(second.count("/_apis/connectionData"), 0)

    def test_azure_ci_counts_only_build_and_status_policies(self):
        out = self.run_helper("list")
        ci = {r[6].rsplit("/", 1)[1]: r[8] for r in rows(out, "pr") if r[1] == "azure"}
        self.assertEqual(ci, {"3107": "fail", "842": "pass", "57": "pending", "3099": "none", "55": "pass"})

    def test_a_required_reviewer_who_has_not_voted_holds_an_azure_pr_at_review(self):
        out = self.run_helper("list")
        review = {r[6].rsplit("/", 1)[1]: r[9] for r in rows(out, "pr") if r[1] == "azure"}
        self.assertEqual(review["57"], "required")
        self.assertEqual(review["842"], "approved")

    def test_an_unreadable_policy_answer_is_pending_not_passing(self):
        os.remove(os.path.join(self.forge, "az-contoso-policy-842.json"))
        out = self.run_helper("list")
        offline = [r for r in rows(out, "pr") if r[6].endswith("/pullrequest/842")][0]
        self.assertEqual(offline[8], "pending")

    def test_azure_ids_belong_to_the_account_that_asked(self):
        self.run_helper("list")
        mock.write(self.forge, "az-profile.json", {"id": "other-profile", "displayName": "Other User"})
        for org in mock.AZ_ORGS:
            mock.write(self.forge, f"az-{org}-me.json", {"authenticatedUser": {"id": "other-identity"}})
        before = len(self.calls())
        self.run_helper("list")
        second = self.calls()[before:]
        self.assertEqual(second.count("searchCriteria.creatorId=other-identity"), len(mock.AZ_ORGS))
        self.assertNotIn(f"searchCriteria.creatorId={mock.AZ_USER}", second)

    def test_an_expired_az_login_is_logged_out(self):
        pathlib.Path(self.forge, "az-expired").touch()
        out = self.run_helper("list")
        self.assertIn(["forge", "azure", "dev.azure.com", "logged-out", "", "az login"], rows(out, "forge"))

    def test_an_unreadable_azure_answer_fails_its_organization_only(self):
        mock.write(self.forge, "az-fabrikam-prs.json", {"count": 1, "value": ["not a pull request"]})
        out = self.run_helper("list")
        failed = [f[2] for f in rows(out, "forge") if f[1] == "azure" and f[3] == "error"]
        self.assertEqual(failed, ["dev.azure.com/fabrikam"])
        self.assertEqual(len([r for r in rows(out, "pr") if r[1] == "github"]), len(mock.GH_PRS))

    def test_every_azure_remote_form_names_the_same_repository(self):
        loader = importlib.machinery.SourceFileLoader("my_prs", HELPER)
        helper = types.ModuleType("my_prs")
        loader.exec_module(helper)
        want = ("dev.azure.com", "contoso/mobile app/app")
        for url in [
            "https://contoso@dev.azure.com/contoso/Mobile%20App/_git/app",
            "git@ssh.dev.azure.com:v3/contoso/Mobile%20App/app",
            "ssh://git@ssh.dev.azure.com/v3/contoso/Mobile%20App/app",
            "https://contoso.visualstudio.com/Mobile%20App/_git/app",
            "https://contoso.visualstudio.com/DefaultCollection/Mobile%20App/_git/app",
            "contoso@vs-ssh.visualstudio.com:v3/contoso/Mobile%20App/app",
        ]:
            self.assertEqual(helper.remote_key(url), want, url)
        self.assertEqual(helper.remote_key("https://dev.azure.com/fabrikam/_git/Ops"), ("dev.azure.com", "fabrikam/ops/ops"))
        self.assertEqual(helper.remote_key("git@github.com:acme/api.git"), ("github.com", "acme/api"))

    def test_azure_devops_without_az_or_logged_out_is_a_state(self):
        os.remove(os.path.join(self.bin, "az"))
        out = self.run_helper("list")
        self.assertIn(["forge", "azure", "-", "missing", "", "az is not installed"], rows(out, "forge"))
        self.tools("az")
        mock.scenario(self.forge, "az-logged-out")
        out = self.run_helper("list")
        self.assertIn(["forge", "azure", "dev.azure.com", "logged-out", "", "az login"], rows(out, "forge"))
        self.assertEqual([r for r in rows(out, "pr") if r[1] == "azure"], [])

    def test_a_failing_azure_organization_does_not_hide_the_others(self):
        os.remove(os.path.join(self.forge, "az-fabrikam-prs.json"))
        out = self.run_helper("list")
        forges = rows(out, "forge")
        self.assertIn(["forge", "azure", "dev.azure.com", "ok", "Mock User", ""], forges)
        failed = [f for f in forges if f[1] == "azure" and f[3] == "error"]
        self.assertEqual([f[2] for f in failed], ["dev.azure.com/fabrikam"])
        orgs = {r[3].split("/")[0] for r in rows(out, "pr") if r[1] == "azure"}
        self.assertEqual(orgs, {"contoso"})

    def test_an_azure_pr_names_the_local_clone_of_its_repository(self):
        env = {k: v for k, v in os.environ.items() if k not in GIT_LOCATION}
        clones = {
            "app": "https://contoso@dev.azure.com/contoso/Mobile%20App/_git/app",
            "pipelines": "git@ssh.dev.azure.com:v3/fabrikam/Ops/pipelines",
        }
        for name, remote in clones.items():
            path = os.path.join(self.root, "src", name)
            os.makedirs(path)
            subprocess.run(["git", "init", "-q", path], check=True, env=env)
            subprocess.run(["git", "-C", path, "remote", "add", "origin", remote], check=True, env=env)
        out = self.run_helper("list", "--", *(os.path.join(self.root, "src", n) for n in clones))
        paths = {r[6]: r[14] for r in rows(out, "pr")}
        self.assertEqual(paths["https://dev.azure.com/contoso/Mobile%20App/_git/app/pullrequest/842"], os.path.join(self.root, "src", "app"))
        self.assertEqual(paths["https://dev.azure.com/fabrikam/Ops/_git/pipelines/pullrequest/57"], os.path.join(self.root, "src", "pipelines"))

    def test_list_keeps_a_cache_that_cached_reads_without_asking_a_forge(self):
        self.assertEqual(self.run_helper("list", "--cached"), "")
        fresh = self.run_helper("list")
        before = self.calls()
        self.assertEqual(self.run_helper("list", "--cached"), fresh)
        self.assertEqual(self.calls(), before)

    def test_a_title_cannot_break_the_row(self):
        mock.GH_PRS[0]["title"] = "tab\there\nnewline"
        try:
            mock.scenario(self.forge, "full")
            out = self.run_helper("list")
        finally:
            mock.GH_PRS[0]["title"] = "fix: retry the webhook when the signature clock drifts"
        titles = [r[5] for r in rows(out, "pr")]
        self.assertIn("tab here newline", titles)

    def test_a_pr_names_the_local_clone_of_its_repository(self):
        clone = os.path.join(self.root, "src", "api")
        os.makedirs(clone)
        env = {k: v for k, v in os.environ.items() if k not in GIT_LOCATION}
        subprocess.run(["git", "init", "-q", clone], check=True, env=env)
        subprocess.run(["git", "-C", clone, "remote", "add", "origin", "git@github.com:acme/api.git"], check=True, env=env)
        out = self.run_helper("list", "--", clone, os.path.join(self.root, "nowhere"))
        paths = {r[6]: r[14] for r in rows(out, "pr")}
        self.assertEqual(paths["https://github.com/acme/api/pull/412"], clone)
        self.assertEqual(paths["https://github.com/acme/web/pull/1873"], "")

    def test_copy_puts_the_url_on_the_clipboard(self):
        target = os.path.join(self.root, "clipboard")
        fake = os.path.join(self.bin, "wl-copy")
        with open(fake, "w") as f:
            f.write(f"#!/bin/sh\ncat > {target}\n")
        os.chmod(fake, 0o755)
        os.symlink(shutil.which("cat"), os.path.join(self.bin, "cat"))
        self.assertEqual(self.run_helper("copy", "https://github.com/acme/api/pull/412"), "ok\tcopied\n")
        self.assertEqual(pathlib.Path(target).read_text(), "https://github.com/acme/api/pull/412")

    def test_copy_without_a_clipboard_tool_says_so(self):
        out = self.run_helper("copy", "https://x.invalid", code=1)
        self.assertTrue(out.startswith("error\t"))


if __name__ == "__main__":
    unittest.main()
