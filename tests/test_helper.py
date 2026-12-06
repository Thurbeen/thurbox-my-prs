import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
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
        self.tools("gh", "glab")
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
        self.assertEqual(len(prs), len(mock.GH_PRS) + len(mock.GL_MRS))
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
        self.assertEqual(rows(out, "pr"), [])
        self.assertNotIn("graphql", self.calls())

    def test_a_failing_host_is_reported_and_the_other_forge_still_lists(self):
        os.remove(os.path.join(self.forge, "gh-github.com.json"))
        out = self.run_helper("list")
        github = rows(out, "forge")[0]
        self.assertEqual(github[:4], ["forge", "github", "github.com", "error"])
        self.assertTrue(github[5])
        self.assertEqual(len(rows(out, "pr")), len(mock.GL_MRS))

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
