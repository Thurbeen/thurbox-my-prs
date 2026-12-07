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

AZ_USER = "00000000-0000-4000-8000-000000000001"
AZ_ORGS = ["contoso", "fabrikam"]
AZ_BUILD = "0609b952-1397-4640-95ec-e00a01b2c241"
AZ_STATUS = "cbdc66da-9728-4af8-aada-9a5a32e4a226"
AZ_REVIEWERS = "fa4e907d-c16b-4a4c-9dfa-4906e5d171dd"
AZ_COMMENTS = "c6a1889d-b943-4856-b76f-9e46bb6b0df2"


def az_pr(org, project, repo, number, title, created, policy=(), votes=(), draft=False, conflict=False, branch="feat"):
    return {
        "pullRequestId": number,
        "title": title,
        "isDraft": draft,
        "creationDate": created.replace("Z", ".1234567Z"),
        "sourceRefName": "refs/heads/" + branch,
        "mergeStatus": "conflicts" if conflict else "succeeded",
        "createdBy": {"id": AZ_USER, "displayName": "Mock User"},
        "reviewers": [{"vote": vote, "isRequired": required} for vote, required in votes],
        "repository": {"name": repo, "project": {"id": f"{org}-{project}-id".replace(" ", "-"), "name": project}},
        "_policy": list(policy),
        "_org": org,
    }


AZ_PRS = [
    az_pr("contoso", "Payments", "ledger", 3107, "fix: round the ledger totals before export", ago(hours=7), [(AZ_BUILD, "rejected"), (AZ_REVIEWERS, "queued")], [(0, True)], branch="ledger-rounding"),
    az_pr("contoso", "Mobile App", "app", 842, "feat: offline mode for the receipt list", ago(days=1, hours=5), [(AZ_BUILD, "approved"), (AZ_STATUS, "approved")], [(10, True), (0, False)], branch="offline-receipts"),
    az_pr("fabrikam", "Ops", "pipelines", 57, "chore: cache the build agents' tool directory", ago(hours=3), [(AZ_BUILD, "running"), (AZ_COMMENTS, "rejected")], [(10, False), (0, True)], branch="agent-cache"),
    az_pr("contoso", "Payments", "ledger", 3099, "feat: multi-currency settlement", ago(days=4), [], [], draft=True, branch="multi-currency"),
    az_pr("fabrikam", "Ops", "pipelines", 55, "fix: retry the artifact upload", ago(days=2), [(AZ_BUILD, "approved"), (AZ_REVIEWERS, "rejected")], [(-5, True)], conflict=True, branch="upload-retry"),
]


def az_fixtures(root, prs, logged_in=True, extension=True):
    for name in os.listdir(root):
        if name.startswith("az-"):
            os.remove(os.path.join(root, name))
    if logged_in:
        write(root, "az-account.json", {"user": {"name": "mock-user@example.invalid", "type": "user"}})
    write(root, "az-profile.json", {"id": AZ_USER, "displayName": "Mock User"})
    write(root, "az-accounts.json", {"count": len(AZ_ORGS), "value": [{"accountName": org} for org in AZ_ORGS]})
    for org in AZ_ORGS:
        write(root, f"az-{org}-me.json", {"authenticatedUser": {"id": AZ_USER}})
        mine = [{k: v for k, v in pr.items() if not k.startswith("_")} for pr in prs if pr["_org"] == org]
        write(root, f"az-{org}-prs.json", {"count": len(mine), "value": mine})
        for pr in prs:
            if pr["_org"] == org:
                value = [{"status": status, "configuration": {"type": {"id": kind}}} for kind, status in pr["_policy"]]
                write(root, f"az-{org}-policy-{pr['pullRequestId']}.json", {"count": len(value), "value": value})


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
    az_fixtures(root, [] if name == "empty" else AZ_PRS, logged_in=name not in ("az-logged-out", "glab-logged-out"))


if __name__ == "__main__":
    scenario(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "full")
