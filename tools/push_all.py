#!/usr/bin/env python3
"""把一个本地目录完整推送到 GitHub 仓库（Git Data API 批量提交）。"""
import base64, json, os, sys, urllib.request, urllib.error, concurrent.futures

API = "https://api.github.com"
TOKEN = open(os.path.expanduser("~/.dsh/keys/github.token")).read().strip()
REPO = "yq-ui/dsh-ai-platform"
BRANCH = "main"

import time

def req(method, path, data=None, timeout=180, attempts=5):
    body = json.dumps(data).encode() if data is not None else None
    last = None
    for i in range(attempts):
        r = urllib.request.Request(API + path, method=method, headers={
            "Authorization": "Bearer " + TOKEN, "Accept": "application/vnd.github+json",
            "User-Agent": "push-all"})
        try:
            with urllib.request.urlopen(r, body, timeout=timeout) as f:
                return f.status, json.loads(f.read().decode() or "{}")
        except urllib.error.HTTPError as e:
            payload = json.loads(e.read().decode() or "{}")
            if e.code in (429, 500, 502, 503, 504) and i < attempts - 1:
                time.sleep(3 * (i + 1)); last = payload; continue
            return e.code, payload
        except (urllib.error.URLError, TimeoutError, OSError) as e:
            last = e
            if i < attempts - 1:
                time.sleep(3 * (i + 1)); continue
            return 0, {"error": str(e)}
    return 0, {"error": str(last)}

SKIP_DIRS = {".git", "node_modules", ".dart_tool", "build", ".gradle", "__pycache__", ".idea"}

def collect(root):
    out = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for fn in filenames:
            full = os.path.join(dirpath, fn)
            rel = os.path.relpath(full, root).replace(os.sep, "/")
            try: size = os.path.getsize(full)
            except OSError: continue
            out.append((rel, full, size))
    return out

def blob(args):
    rel, full, _ = args
    try:
        raw = open(full, "rb").read()
    except OSError:
        return rel, None
    for attempt in range(3):
        st, d = req("POST", f"/repos/{REPO}/git/blobs",
                    {"content": base64.b64encode(raw).decode(), "encoding": "base64"}, timeout=300)
        if st in (200, 201):
            return rel, d.get("sha")
        time.sleep(2)
    return rel, None

def main(root):
    files = collect(root)
    print(f"files: {len(files)}  total: {sum(f[2] for f in files)/1048576:.1f}MB", flush=True)
    # 1) 建 blob
    blobs = {}
    done = 0
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
        for rel, sha in ex.map(blob, files):
            done += 1
            if sha: blobs[rel] = sha
            if done % 500 == 0: print(f"  blobs {done}/{len(files)}", flush=True)
    print(f"blobs ok: {len(blobs)}", flush=True)
    if not blobs: sys.exit("no blobs created")

    # 2) 建 tree
    tree = [{"path": p, "mode": "100755" if os.access(os.path.join(root, p), os.X_OK) else "100644",
             "type": "blob", "sha": s} for p, s in blobs.items()]
    st, d = req("POST", f"/repos/{REPO}/git/trees", {"tree": tree}, timeout=600)
    if st not in (200, 201): sys.exit(f"tree failed: {st} {d.get('message')}")
    tree_sha = d["sha"]
    print("tree:", tree_sha, flush=True)

    # 3) 建 commit
    st, base = req("GET", f"/repos/{REPO}/git/ref/heads/{BRANCH}")
    parents = [base["object"]["sha"]] if st == 200 else []
    payload = {"message": "feat: 完整的 DSH AI Platform 平台源码（自包含构建）", "tree": tree_sha}
    if parents: payload["parents"] = parents
    st, c = req("POST", f"/repos/{REPO}/git/commits", payload, timeout=300)
    if st not in (200, 201): sys.exit(f"commit failed: {st} {c.get('message')}")
    commit = c["sha"]
    print("commit:", commit, flush=True)

    # 4) 更新 ref
    if parents:
        st, u = req("PATCH", f"/repos/{REPO}/git/refs/heads/{BRANCH}", {"sha": commit, "force": True})
    else:
        st, u = req("POST", f"/repos/{REPO}/git/refs", {"ref": f"refs/heads/{BRANCH}", "sha": commit})
    print("ref:", st, u.get("message", ""))

if __name__ == "__main__":
    main(sys.argv[1])
