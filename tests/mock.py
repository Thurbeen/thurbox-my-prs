#!/usr/bin/env python3
import datetime
import json
import os
import sys

NOW = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)


def ago(**delta):
    return (NOW - datetime.timedelta(**delta)).isoformat().replace("+00:00", "Z")


def gh_pr(repo, number, title, created, ci=None, review=None, draft=False, conflict=False, branch="feat"):
    return {
        "number": number,
        "title": title,
        "url": f"https://github.com/{repo}/pull/{number}",
        "isDraft": draft,
        "createdAt": created,
        "updatedAt": created,
        "headRefName": branch,
        "reviewDecision": review,
        "mergeable": "CONFLICTING" if conflict else "MERGEABLE",
        "repository": {"nameWithOwner": repo},
        "commits": {"nodes": [{"commit": {"statusCheckRollup": ci and {"state": ci}}}]},
    }


def gl_mr(host, project, iid, title, created, pipeline=None, approved=False, status="NOT_APPROVED", draft=False, conflicts=False, branch="feat"):
    return {
        "iid": str(iid),
        "title": title,
        "webUrl": f"https://{host}/{project}/-/merge_requests/{iid}",
        "draft": draft,
        "createdAt": created,
        "updatedAt": created,
        "sourceBranch": branch,
        "approved": approved,
        "detailedMergeStatus": status,
        "conflicts": conflicts,
        "project": {"fullPath": project},
        "headPipeline": pipeline and {"status": pipeline},
    }


GH_PRS = [
    gh_pr("acme/api", 412, "fix: retry the webhook when the signature clock drifts", ago(hours=5), "FAILURE", None, branch="fix-webhook-drift"),
    gh_pr("acme/web", 1873, "feat: dark mode for the billing pages", ago(days=2, hours=3), "SUCCESS", "CHANGES_REQUESTED", branch="dark-billing"),
    gh_pr("acme/api", 409, "feat: paginate the audit log export", ago(days=1, hours=2), "SUCCESS", "APPROVED", branch="audit-pages"),
    gh_pr("octo/cli", 88, "docs: install with a single command", ago(minutes=40), "PENDING", "REVIEW_REQUIRED", branch="install-docs"),
    gh_pr("acme/web", 1869, "refactor: move the session store to a hook", ago(days=6), "SUCCESS", "REVIEW_REQUIRED", conflict=True, branch="session-hook"),
    gh_pr("octo/cli", 85, "feat: shell completions for zsh and fish", ago(days=9), None, None, draft=True, branch="completions"),
]

GL_HOST = "gitlab.example.com"
GL_MRS = [
    gl_mr(GL_HOST, "platform/infra", 231, "chore: bump the runner image to 24.04", ago(hours=20), "SUCCESS", True, "MERGEABLE", branch="runner-2404"),
    gl_mr(GL_HOST, "platform/infra", 229, "feat: blue/green deploys for the gateway", ago(days=3), "RUNNING", False, "NOT_APPROVED", branch="blue-green"),
    gl_mr(GL_HOST, "platform/docs", 57, "Draft: the on-call handbook", ago(days=14), None, False, "DRAFT_STATUS", draft=True, branch="oncall"),
]


def write(root, name, value):
    with open(os.path.join(root, name), "w") as f:
        json.dump(value, f)


def scenario(root, name):
    os.makedirs(root, exist_ok=True)
    gh_hosts = {"hosts": {"github.com": [{"state": "success", "active": True, "host": "github.com", "login": "mock-user"}]}}
    gl_ok = {"hosts": [{"host": GL_HOST, "state": "success"}]}
    gl_out = {"hosts": [{"host": GL_HOST, "state": "error", "error": "401 Unauthorized"}]}
    prs, mrs = GH_PRS, GL_MRS
    if name == "empty":
        prs, mrs = [], []
    write(root, "gh-hosts.json", gh_hosts)
    write(root, "glab-hosts.json", gl_out if name == "glab-logged-out" else gl_ok)
    write(root, "gh-github.com.json", {"data": {"viewer": {"login": "mock-user"}, "search": {"issueCount": len(prs), "nodes": prs}}})
    write(root, f"glab-{GL_HOST}.json", {"data": {"currentUser": {"username": "mock-user", "authoredMergeRequests": {"nodes": mrs}}}})


if __name__ == "__main__":
    scenario(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "full")
