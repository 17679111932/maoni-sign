#!/usr/bin/env python3
"""Push local commits to GitHub via REST API when github.com git transport is blocked.

Creates blobs + tree + commit from local uncommitted-on-remote commits and updates
the branch ref. This triggers GitHub Actions the same way a normal push does.

Usage: python deploy/push_via_api.py [branch]
"""
import sys
import os
import json
import base64
import subprocess
import urllib.request
import urllib.error
import ssl

REPO = "17679111932/feather-cert"
BRANCH = sys.argv[1] if len(sys.argv) > 1 else "main"
API = "https://api.github.com"
PROXY = os.environ.get("HTTPS_PROXY", "http://127.0.0.1:14856")


REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def git(*args):
    out = subprocess.check_output(["git", *args], cwd=REPO_ROOT)
    return out.decode("utf-8", "replace").strip()


def _git_rc(*args):
    """Like git() but returns (rc, stdout, stderr) without raising."""
    p = subprocess.run(["git", *args], cwd=REPO_ROOT,
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    return (p.returncode,
            p.stdout.decode("utf-8", "replace").strip(),
            p.stderr.decode("utf-8", "replace").strip())


def token():
    # Read PAT stored by git credential helper
    p = subprocess.run(
        ["git", "credential", "fill"],
        input=b"protocol=https\nhost=github.com\n\n",
        stdout=subprocess.PIPE, cwd=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    )
    d = {}
    for line in p.stdout.decode("utf-8", "replace").splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            d[k] = v
    return d.get("password", "")


CTX = ssl._create_unverified_context()
OPENER = urllib.request.build_opener(
    urllib.request.ProxyHandler({"http": PROXY, "https": PROXY}),
    urllib.request.HTTPSHandler(context=CTX),
)
TOKEN = token()
HEADERS = {
    "Authorization": "Bearer " + TOKEN,
    "Accept": "application/vnd.github+json",
    "Content-Type": "application/json",
    "User-Agent": "feather-api-push",
}


def api(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(API + path, data=data, headers=HEADERS, method=method)
    try:
        with OPENER.open(req, timeout=60) as r:
            return json.loads(r.read().decode("utf-8", "replace"))
    except urllib.error.HTTPError as e:
        detail = e.read().decode("utf-8", "replace")
        raise RuntimeError("API %s %s -> HTTP %s: %s" % (method, path, e.code, detail[:600]))


def main():
    remote_sha = api("GET", "/repos/%s/git/ref/heads/%s" % (REPO, BRANCH))["object"]["sha"]
    local_head = git("rev-parse", "HEAD")
    print("remote %s: %s" % (BRANCH, remote_sha[:10]))
    print("local HEAD:  %s" % local_head[:10])

    # Files changed between remote tip and local HEAD.
    # The remote tip may be an API-created commit not present locally; in that
    # case fall back to the local HEAD's own commit diff (last commit's files).
    base = remote_sha
    rc, _, _ = _git_rc("cat-file", "-e", remote_sha + "^{commit}")
    if rc != 0:
        print("remote tip %s not in local repo; using last local commit as diff base" % remote_sha[:10])
        base = git("rev-parse", "HEAD~1")
    changed = git("diff", "--name-only", base, local_head).splitlines()
    changed = [f for f in changed if f.strip()]
    if not changed:
        print("Nothing to push: local HEAD matches remote.")
        return

    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    tree_entries = []
    for path in changed:
        full = os.path.join(root, path)
        if not os.path.isfile(full):
            print("Delete: " + path)
            tree_entries.append({"path": path, "mode": "100644", "type": "blob", "sha": None})
            continue
        content = open(full, "rb").read()
        blob = api("POST", "/repos/%s/git/blobs" % REPO, {
            "content": base64.b64encode(content).decode("ascii"),
            "encoding": "base64",
        })
        tree_entries.append({"path": path, "mode": "100644", "type": "blob", "sha": blob["sha"]})
        print("blob: %s (%d bytes)" % (path, len(content)))

    if not tree_entries:
        raise RuntimeError("No tree entries produced")

    base_commit = api("GET", "/repos/%s/git/commits/%s" % (REPO, remote_sha))
    new_tree = api("POST", "/repos/%s/git/trees" % REPO, {
        "base_tree": base_commit["tree"]["sha"],
        "tree": tree_entries,
    })
    message = git("log", "-1", "--format=%B", local_head)
    new_commit = api("POST", "/repos/%s/git/commits" % REPO, {
        "message": message,
        "tree": new_tree["sha"],
        "parents": [remote_sha],
    })
    api("PATCH", "/repos/%s/git/refs/heads/%s" % (REPO, BRANCH), {
        "sha": new_commit["sha"],
        "force": False,
    })
    print("Pushed via API: %s -> %s" % (BRANCH, new_commit["sha"][:10]))
    print("Actions should be triggered by the ref update.")


if __name__ == "__main__":
    main()
