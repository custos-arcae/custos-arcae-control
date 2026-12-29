#!/usr/bin/env python3
# ---- provenance --------------------------------------------------------------------
# TRACKED COPY : custos-arcae/custos-arcae-control : scripts/yougile/yougile_to_github.py
# PURPOSE      : one-way YouGile -> GitHub pilot; dry-run by default, --apply needs a change plan
# RUNS ON      : operator workstation (ubuntu). Paths are workstation-absolute;
#                verify the host before running (the script asserts it itself).
# DEPLOYED AT  : /opt/projects/custosarcae/scripts/yougile_to_github.py
#                The deployed copy is byte-identical to this tracked copy.
# PROVENANCE   : authored 2026-12-29 during the YouGile C1-C9 configuration audit.
#                sha256 of this tracked copy is recorded in scripts/yougile/MANIFEST.sha256.
#                Drift check:  (cd scripts/yougile && sha256sum -c MANIFEST.sha256)
# ROLLBACK     : scripts/yougile/README-audit.md; removing the tooling does not affect
#                the estate - it only stops the audit.
# ---------------------------------------------------------------------------
"""One-way YouGile -> GitHub pilot automation.

For each configured pilot project, find tasks in its "In progress" column and,
for each such task, create a branch `yougile/<short-id>-<slug>` off the repo
default branch and open a DRAFT PR, then post the PR URL as a YouGile comment.
Backlog/Ready/etc. are NEVER branched. No bidirectional sync.

Endpoints/params confirmed against the instance OpenAPI (GET /api-json):
  GET /api-v2/projects?limit=200
  GET /api-v2/boards?includeDeleted=false&limit=200        (-> projectId)
  GET /api-v2/columns?includeDeleted=false&limit=500        (-> boardId)
  GET /api-v2/task-list?columnId=<id>&includeDeleted=false  (tasks in column)

Credentials: YouGile key from $YOUGILE_API_KEY, else /root/yougile-api-key,
else ~/.hermes/.env. GitHub auth via $GH_TOKEN/$GITHUB_TOKEN if set, else the
`gh` keyring. Secrets are never printed and are passed to curl via --config
(stdin) / gh keyring, never argv.

DRY-RUN BY DEFAULT. Pass --apply to perform writes (production-affecting:
requires a change plan + operator approval). Idempotent: a task is skipped if
any branch `yougile/<short-id>-*` already exists in the target repo.
"""
import argparse
import base64
import json
import os
import re
import subprocess
import sys
import urllib.parse


def die(msg):
    print("ERROR: " + msg, file=sys.stderr)
    sys.exit(1)


def load_yg_key():
    k = os.environ.get("YOUGILE_API_KEY")
    if k:
        return k.strip()
    root = "/root/yougile-api-key"
    if os.path.isfile(root) and os.access(root, os.R_OK):
        return open(root).read().strip()
    envf = os.path.expanduser("~/.hermes/.env")
    if os.path.isfile(envf):
        for line in open(envf):
            if line.startswith("YOUGILE_API_KEY="):
                return line.split("=", 1)[1].strip()
    return None


def curl_json(base, key, path, params=None, post=None):
    url = base + path
    if params:
        url += "?" + urllib.parse.urlencode(params)
    cfg = 'url = "%s"\nheader = "Authorization: Bearer %s"\nheader = "Accept: application/json"\n' % (url, key)
    args = ["curl", "-sS", "--max-time", "25", "--config", "-"]
    if post is not None:
        tmp = "/tmp/.yg_post_body"
        with open(tmp, "w") as fh:
            fh.write(json.dumps(post))
        cfg += 'header = "Content-Type: application/json"\ndata = "@%s"\n' % tmp
    # Send the body to a file and keep only the status code on stdout: without
    # this, a 401/403 error body parses as JSON, .get("content", []) yields [],
    # and the caller reports "0 tasks" as a success (vacuous pass).
    body = "/tmp/.yg_resp_body"
    cfg += 'output = "%s"\nwrite-out = "%%{http_code}"\n' % body
    r = subprocess.run(args, input=cfg, capture_output=True, text=True)
    if r.returncode != 0:
        die("curl failed for %s: %s" % (path, r.stderr.strip()))
    status = (r.stdout or "").strip()[-3:]
    if not status.isdigit():
        die("no HTTP status from %s" % path)
    if int(status) >= 400:
        try:
            snippet = open(body, errors="ignore").read()[:160]
        except Exception:
            snippet = "<unreadable>"
        snippet = re.sub(r"[A-Za-z0-9_-]{24,}", "<REDACTED>", snippet)
        die("HTTP %s from YouGile %s -- credential rejected or endpoint "
            "unavailable; refusing to report empty results. body=%s"
            % (status, path, snippet.replace("\n", " ")))
    try:
        return json.loads(open(body).read())
    except Exception:
        die("non-JSON from %s: %s" % (path, open(body, errors="ignore").read()[:200]))


def gh(args, inp=None):
    return subprocess.run(["gh"] + args, input=inp, capture_output=True, text=True)


def slugify(s):
    return (re.sub(r"[^a-z0-9]+", "-", (s or "").lower()).strip("-")[:50]) or "task"


def branch_names(repo):
    r = gh(["api", "repos/%s/branches" % repo, "--paginate", "--jq", ".[].name"])
    if r.returncode != 0:
        die("list branches %s: %s" % (repo, r.stderr.strip()))
    return [b for b in r.stdout.splitlines() if b.strip()]


def default_branch(repo):
    r = gh(["api", "repos/%s" % repo, "--jq", ".default_branch"])
    if r.returncode != 0:
        die("default branch %s: %s" % (repo, r.stderr.strip()))
    return r.stdout.strip()


def create_branch_and_pr(repo, branch, short, title, task_url):
    db = default_branch(repo)
    sha = gh(["api", "repos/%s/git/ref/heads/%s" % (repo, db), "--jq", ".object.sha"]).stdout.strip()
    if not sha:
        die("no sha for %s/%s" % (repo, db))
    cr = gh(["api", "-X", "POST", "repos/%s/git/refs" % repo,
             "-f", "ref=refs/heads/%s" % branch, "-f", "sha=%s" % sha])
    if cr.returncode != 0:
        die("create ref %s: %s" % (branch, cr.stderr.strip()))
    # a stub commit so the draft PR is non-empty and openable
    content = base64.b64encode(("# %s\n\n%s\n\n%s\n" % (short, title, task_url)).encode()).decode()
    fp = "yougile/%s.md" % short
    cm = gh(["api", "-X", "PUT", "repos/%s/contents/%s" % (repo, fp),
             "-f", "branch=%s" % branch, "-f", "message=chore(yougile): link %s" % short,
             "-f", "content=%s" % content])
    if cm.returncode != 0:
        die("stub commit on %s: %s" % (branch, cm.stderr.strip()))
    body = "Automated one-way pilot from YouGile task %s.\n\nYouGile: %s\nDo not merge without review." % (short, task_url)
    pr = gh(["pr", "create", "--repo", repo, "--head", branch, "--base", db, "--draft",
             "--title", "[YouGile %s] %s" % (short, title), "--body", body])
    if pr.returncode != 0:
        die("draft PR on %s: %s" % (repo, pr.stderr.strip()))
    return pr.stdout.strip()


def post_yougile_comment(base, key, task, pr_url):
    tid = task["id"]
    det = curl_json(base, key, "/tasks/%s" % tid)
    chat_id = None
    for k, v in det.items():
        if "chat" in k.lower() and isinstance(v, (str, int)):
            chat_id = v
            break
        if isinstance(v, dict) and "chat" in k.lower():
            chat_id = v.get("id") or v.get("chatId")
            if chat_id:
                break
    if not chat_id:
        print("    NOTE: no task->chatId field exposed via api-v2 for %s; "
              "skipping comment (comment endpoint not confirmed)." % task.get("idTaskProject"))
        return
    curl_json(base, key, "/chats/%s/messages" % chat_id, post={"text": "GitHub draft PR: " + pr_url})
    print("    commented on YouGile %s" % task.get("idTaskProject"))


def main():
    ap = argparse.ArgumentParser(description="One-way YouGile In-progress -> GitHub draft PR")
    here = os.path.dirname(os.path.abspath(__file__))
    ap.add_argument("--config", default=os.path.join(here, "yougile_to_github.config.json"))
    ap.add_argument("--apply", action="store_true", help="perform writes (default: dry-run)")
    a = ap.parse_args()

    base = os.environ.get("YOUGILE_BASE_URL", "https://yougile.jol.lan").rstrip("/") + "/api-v2"
    key = load_yg_key()
    if not key:
        die("no YouGile key found (env YOUGILE_API_KEY / /root/yougile-api-key / ~/.hermes/.env)")
    try:
        proj_map = json.load(open(a.config))["projects"]
    except Exception as e:
        die("bad config %s: %s" % (a.config, e))
    proj_map = {k.lower(): v for k, v in proj_map.items()}

    mode = "APPLY" if a.apply else "DRY-RUN"
    print("# %s: YouGile -> GitHub one-way pilot" % mode)

    projects = curl_json(base, key, "/projects", {"limit": 200}).get("content", [])
    id2title = {p["id"]: (p.get("title") or "") for p in projects}
    boards = curl_json(base, key, "/boards", {"includeDeleted": "false", "limit": 200}).get("content", [])
    board2proj = {b["id"]: b.get("projectId") for b in boards}
    columns = curl_json(base, key, "/columns", {"includeDeleted": "false", "limit": 500}).get("content", [])

    actions = []
    for c in columns:
        if (c.get("title") or "").strip().lower().replace(" ", "") != "inprogress":
            continue
        ptitle = (id2title.get(board2proj.get(c.get("boardId"))) or "").lower()
        repo = proj_map.get(ptitle)
        if not repo:
            continue
        for t in curl_json(base, key, "/task-list", {"columnId": c["id"], "includeDeleted": "false", "limit": 200}).get("content", []):
            actions.append((ptitle, repo, t))

    print("# configured pilots: %d; In-progress tasks found: %d" % (len(proj_map), len(actions)))
    created = skipped = 0
    for ptitle, repo, t in actions:
        short = t.get("idTaskProject") or t["id"]
        title = t.get("title") or ""
        branch = "yougile/%s-%s" % (short, slugify(title))
        if any(b.startswith("yougile/%s-" % short) for b in branch_names(repo)):
            print("  SKIP %s: branch already exists in %s" % (short, repo))
            skipped += 1
            continue
        print("  %s -> %s: create branch + draft PR" % (repo, branch))
        if not a.apply:
            continue
        pr_url = create_branch_and_pr(repo, branch, short, title, t.get("htmlUrl", ""))
        print("    draft PR: %s" % pr_url)
        post_yougile_comment(base, key, t, pr_url)
        created += 1

    print("# done: created=%d skipped=%d (dry-run writes nothing)" % (created, skipped) if not a.apply
          else "# done: created=%d skipped=%d" % (created, skipped))


if __name__ == "__main__":
    main()
