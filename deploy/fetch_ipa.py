# -*- coding: utf-8 -*-
"""
GitHub Actions IPA fetcher for feather-cert.

Waits for the "Build IPA" workflow run of a given commit to finish, then
downloads the Feather-unsigned artifact and extracts Feather.ipa locally.

Usage:
    python deploy/fetch_ipa.py                       # wait for current HEAD's build, then download
    python deploy/fetch_ipa.py --sha 1f92db5         # target a specific commit
    python deploy/fetch_ipa.py --out D:\\downloads    # custom output directory
    python deploy/fetch_ipa.py --timeout 1800        # max wait seconds for the build
    python deploy/fetch_ipa.py --poll 15             # poll interval seconds

Auth: reads a GitHub PAT from the GITHUB_TOKEN env var, or from git credential
store (the PAT already used for push). No token needs to be written here.
Proxy: auto-detected from `git config --get http.proxy` (no manual setting).
"""
import os
import sys
import io
import json
import time
import zipfile
import tempfile
import subprocess
import argparse
import shutil

REPO = "17679111932/feather-cert"
API = "https://api.github.com"
ARTIFACT_NAME = "Feather-unsigned"
WORKFLOW_NAME = "Build IPA"

HERE = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.dirname(HERE)
WORKSPACE = os.path.dirname(REPO_ROOT)
DEFAULT_OUT = os.path.join(WORKSPACE, "downloads")


def log(msg):
    print("[ipa] " + str(msg), flush=True)


def err(msg):
    print("[error] " + str(msg), file=sys.stderr, flush=True)


def _run(cmd, timeout=60):
    """Run a command, return (rc, stdout, stderr) as text."""
    p = subprocess.run(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        timeout=timeout,
    )
    return (
        p.returncode,
        p.stdout.decode("utf-8", "replace"),
        p.stderr.decode("utf-8", "replace"),
    )


def get_token():
    """Prefer GITHUB_TOKEN env var, else read PAT from git credential store."""
    token = os.environ.get("GITHUB_TOKEN", "").strip()
    if token:
        return token
    try:
        proc = subprocess.Popen(
            ["git", "credential", "fill"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
        out, _ = proc.communicate(b"protocol=https\nhost=github.com\n\n", timeout=30)
        data = {}
        for line in out.decode("utf-8", "replace").splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                data[k] = v
        return data.get("password", "").strip()
    except Exception as e:
        err("could not read git credentials: %s" % e)
        return ""


def get_proxy():
    """Proxy: prefer git config (the one used for GitHub push, proven to work),
    then fall back to env vars. The WorkBuddy env proxy often points elsewhere."""
    try:
        rc, out, _ = _run(["git", "config", "--get", "http.proxy"])
        if rc == 0 and out.strip():
            return out.strip()
    except Exception:
        pass
    for var in ("HTTPS_PROXY", "https_proxy", "HTTP_PROXY", "http_proxy"):
        val = os.environ.get(var, "").strip()
        if val:
            return val
    return ""


def curl_common():
    """Base curl flags: proxy, TLS bypass (corporate proxy), HTTP/1.1."""
    flags = ["-k", "--http1.1", "-s", "-S"]
    proxy = get_proxy()
    if proxy:
        flags += ["--proxy", proxy]
    return flags


def api_get(path, token):
    """GET a GitHub API path, return parsed JSON (or None on failure)."""
    url = API + path
    cmd = ["curl"] + curl_common() + [
        "-m", "60",
        "-H", "Authorization: Bearer " + token,
        "-H", "Accept: application/vnd.github+json",
        "-H", "User-Agent: feather-ipa-fetcher",
        url,
    ]
    try:
        rc, out, stderr = _run(cmd, timeout=90)
    except Exception as e:
        err("API request failed: %s" % e)
        return None
    if rc != 0:
        err("curl error: %s" % stderr.strip())
        return None
    try:
        return json.loads(out)
    except Exception:
        err("API returned non-JSON: " + out[:200])
        return None


def current_head_sha():
    rc, out, _ = _run(["git", "-C", REPO_ROOT, "rev-parse", "HEAD"])
    return out.strip()[:40] if rc == 0 else ""


def remote_main_sha(token):
    """Read the current remote main HEAD via API.

    The IPA is built by remote Actions, so the remote commit is the reliable
    locator. Local HEAD can differ (e.g. after an API-based push), which would
    make an exact head_sha lookup fail.
    """
    data = api_get("/repos/%s/git/ref/heads/main" % REPO, token)
    if data and isinstance(data.get("object"), dict):
        return data["object"].get("sha", "").strip()[:40]
    return ""


def _pick_run(data):
    """Pick the newest Build IPA run from an API runs payload."""
    if not data or "workflow_runs" not in data:
        return None
    for run in data["workflow_runs"]:
        if run.get("name") == WORKFLOW_NAME:
            return run
    return data["workflow_runs"][0] if data["workflow_runs"] else None


def find_run(sha, token):
    """Find the Build IPA run for a commit; fall back to the newest build.

    An exact head_sha match is preferred, but if local/remote SHAs diverged or
    the build was triggered via API under a different commit, we still want to
    pick up the latest successful build rather than erroring out.
    """
    if sha:
        data = api_get(
            "/repos/%s/actions/runs?head_sha=%s&per_page=20" % (REPO, sha), token
        )
        run = _pick_run(data)
        if run:
            log("found run by commit %s" % sha[:7])
            return run
        log("no exact run for %s; falling back to latest build" % sha[:7])
    data = api_get("/repos/%s/actions/runs?per_page=20" % REPO, token)
    return _pick_run(data)


def wait_for_run(run_id, timeout, poll, token):
    """Poll a run until completed. Return the final run dict, or None."""
    deadline = time.time() + timeout
    last_status = ""
    while True:
        run = api_get("/repos/%s/actions/runs/%s" % (REPO, run_id), token)
        if not run:
            time.sleep(poll)
            continue
        status = run.get("status")
        if status != last_status:
            log("build status: %s" % status)
            last_status = status
        if status == "completed":
            return run
        if time.time() >= deadline:
            err("timed out waiting for build (id=%s)" % run_id)
            return None
        time.sleep(poll)


def get_artifact(run_id, token):
    data = api_get("/repos/%s/actions/runs/%s/artifacts" % (REPO, run_id), token)
    if not data or "artifacts" not in data:
        return None
    for a in data["artifacts"]:
        if a.get("name") == ARTIFACT_NAME and not a.get("expired"):
            return a
    return data["artifacts"][0] if data["artifacts"] else None


def download_artifact(artifact_id, token, dest_zip):
    """Download artifact zip via curl -L (handles the signed redirect)."""
    url = "%s/repos/%s/actions/artifacts/%s/zip" % (API, REPO, artifact_id)
    cmd = ["curl"] + curl_common() + [
        "-L", "--retry", "4", "--retry-delay", "3", "-m", "900",
        "-H", "Authorization: Bearer " + token,
        "-H", "Accept: application/vnd.github+json",
        "-o", dest_zip,
        "-w", "%{http_code}",
        url,
    ]
    log("downloading artifact (this may take a few minutes over proxy)...")
    try:
        rc, out, stderr = _run(cmd, timeout=960)
    except Exception as e:
        err("download failed: %s" % e)
        return False
    code = out.strip()
    if rc != 0 or code != "200":
        err("download HTTP %s (rc=%s): %s" % (code, rc, stderr.strip()[:300]))
        return False
    if not os.path.isfile(dest_zip) or os.path.getsize(dest_zip) < 10000:
        err("downloaded file missing or too small")
        return False
    log("downloaded %d bytes" % os.path.getsize(dest_zip))
    return True


def extract_ipa(zip_path, out_dir, sha):
    """Extract the .ipa from the artifact zip into out_dir."""
    try:
        z = zipfile.ZipFile(zip_path)
    except Exception as e:
        err("invalid zip: %s" % e)
        return None
    ipa_entries = [n for n in z.namelist() if n.lower().endswith(".ipa")]
    if not ipa_entries:
        err("no .ipa found inside artifact; entries: %s" % z.namelist()[:10])
        return None
    os.makedirs(out_dir, exist_ok=True)
    stamp = time.strftime("%Y%m%d_%H%M%S")
    base = "Feather_%s_%s.ipa" % (sha[:7], stamp)
    dest = os.path.join(out_dir, base)
    with z.open(ipa_entries[0]) as src, open(dest, "wb") as dst:
        shutil.copyfileobj(src, dst)
    z.close()
    log("saved: %s" % dest)
    return dest


def main():
    ap = argparse.ArgumentParser(description="Fetch built IPA from GitHub Actions")
    ap.add_argument("--sha", default="", help="commit SHA (default: current HEAD)")
    ap.add_argument("--out", default=DEFAULT_OUT, help="output directory")
    ap.add_argument("--timeout", type=int, default=1800, help="max build wait seconds")
    ap.add_argument("--poll", type=int, default=15, help="poll interval seconds")
    args = ap.parse_args()

    token = get_token()
    if not token:
        err("no GitHub token found. Set GITHUB_TOKEN or configure git credentials.")
        sys.exit(2)

    # Prefer remote main HEAD (that's what Actions builds); local HEAD only as
    # a fallback. API-based pushes create a remote commit SHA that differs from
    # the local one, so using local HEAD would miss the actual build.
    if args.sha.strip():
        sha = args.sha.strip()
    else:
        sha = remote_main_sha(token) or current_head_sha()
    if not sha:
        err("no commit SHA (pass --sha)")
        sys.exit(2)
    log("target commit: %s" % sha[:7])

    run = find_run(sha, token)
    if not run:
        err("no Build IPA run found for %s" % sha[:7])
        sys.exit(3)
    log("run id: %s (created %s)" % (run["id"], run.get("created_at")))

    if run.get("status") != "completed":
        log("waiting for build to finish (timeout %ds)..." % args.timeout)
        run = wait_for_run(run["id"], args.timeout, args.poll, token)
        if not run:
            sys.exit(4)

    conclusion = run.get("conclusion")
    log("build conclusion: %s" % conclusion)
    if conclusion != "success":
        err("build did not succeed (conclusion=%s)" % conclusion)
        sys.exit(5)

    artifact = get_artifact(run["id"], token)
    if not artifact:
        err("no artifact found on run %s" % run["id"])
        sys.exit(6)
    log("artifact: %s (%d bytes)" % (
        artifact.get("name"), artifact.get("size_in_bytes", 0)
    ))

    fd, tmp_zip = tempfile.mkstemp(prefix="feather_artifact_", suffix=".zip")
    os.close(fd)
    if not download_artifact(artifact["id"], token, tmp_zip):
        os.path.exists(tmp_zip) and os.remove(tmp_zip)
        sys.exit(7)

    result = extract_ipa(tmp_zip, args.out, sha)
    os.path.exists(tmp_zip) and os.remove(tmp_zip)
    if not result:
        sys.exit(8)

    log("done. IPA size: %d bytes" % os.path.getsize(result))


if __name__ == "__main__":
    main()
