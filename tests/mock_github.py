#!/usr/bin/env python3
"""A small stand-in for GitHub's releases, for the client's tests and for trying a release before publishing it.

    mock_github.py ROOT PORT

ROOT/<owner>/<repo>/<tag>/<asset> are the files of releases. A download redirects first, as GitHub does, and takes
Range. The releases API is made from the folders; <tag>/_release.json may hold "prerelease", "draft", "name", "body",
"published_at". <repo>/_repo.json makes the repository one that the search and the repository API know: "id", "topics",
"stars", "created_at", "pushed_at", "description", "private", "downloads". <tag>/_raw/<path> is a file of the
repository at that tag, served at /raw/<owner>/<repo>/<tag>/<path>. ROOT/_faults.json, read on every request, breaks
things:

    {"rate_limit": true, "no_range": true, "rate": bytes per second,
     "drop": {"<asset>": {"after": bytes, "times": n}},       the connection closes in the middle
     "corrupt": {"<asset>": {"times": n}},                    one byte comes wrong
     "status": {"<asset>": 500},
     "api_status": {"<a part of an API path>": 500},
     "api_redirect": {"<a part of an API path>": "http://elsewhere/..."}}

Every request is logged to ROOT/_log.jsonl.
"""

import datetime
import hashlib
import json
import os
import re
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, unquote, urlsplit

root = os.path.abspath(sys.argv[1])
port = int(sys.argv[2])
used = {}


def faults():
    try:
        with open(os.path.join(root, "_faults.json")) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def take(kind, asset):
    """The fault of `kind` for `asset`, if it still has a turn left."""
    fault = faults().get(kind, {}).get(asset)
    if fault is None:
        return None
    key = (kind, asset, json.dumps(fault))
    if used.get(key, 0) >= fault.get("times", 10**9):
        return None
    used[key] = used.get(key, 0) + 1
    return fault


def read_json(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def repository(owner, repo):
    meta = read_json(os.path.join(root, owner, repo, "_repo.json"), None)
    if meta is None:
        return None
    name = "%s/%s" % (owner, repo)
    return {"id": meta.get("id", int(hashlib.md5(name.encode()).hexdigest()[:8], 16)), "name": repo, "full_name": name,
            "owner": {"login": owner}, "private": meta.get("private", False), "topics": meta.get("topics", []),
            "stargazers_count": meta.get("stars", 0), "description": meta.get("description"),
            "created_at": meta.get("created_at", "2026-01-01T00:00:00Z"),
            "pushed_at": meta.get("pushed_at", "2026-01-01T00:00:00Z")}


def repositories():
    for owner in os.listdir(root):
        if os.path.isdir(os.path.join(root, owner)) and not owner.startswith("_"):
            for repo in os.listdir(os.path.join(root, owner)):
                found = repository(owner, repo)
                if found:
                    yield found


def asset(owner, repo, tag, name, downloads):
    path = os.path.join(root, owner, repo, tag, name)
    stat = os.stat(path)
    stamp = "%s/%s/%s/%s/%d/%d" % (owner, repo, tag, name, stat.st_size, stat.st_mtime_ns)
    changed = datetime.datetime.fromtimestamp(stat.st_mtime, datetime.timezone.utc)
    return {"id": int(hashlib.md5(stamp.encode()).hexdigest()[:12], 16), "name": name, "size": stat.st_size,
            "state": "uploaded", "download_count": downloads, "updated_at": changed.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "browser_download_url": "http://127.0.0.1:%d/%s/%s/releases/download/%s/%s"
            % (port, owner, repo, tag, name)}


def releases(owner, repo):
    base = os.path.join(root, owner, repo)
    out = []
    if not os.path.isdir(base):
        return None
    for tag in os.listdir(base):
        folder = os.path.join(base, tag)
        if not os.path.isdir(folder):
            continue
        meta = {}
        meta_path = os.path.join(folder, "_release.json")
        if os.path.isfile(meta_path):
            with open(meta_path) as f:
                meta = json.load(f)
        downloads = read_json(os.path.join(base, "_repo.json"), {}).get("downloads", 0)
        assets = [asset(owner, repo, tag, name, downloads)
                  for name in sorted(os.listdir(folder)) if not name.startswith("_")]
        out.append({"tag_name": tag, "name": meta.get("name", tag), "body": meta.get("body", ""),
                    "prerelease": meta.get("prerelease", "-" in tag.replace("client-", "")),
                    "draft": meta.get("draft", False),
                    "published_at": meta.get("published_at", "2026-01-01T00:00:00Z"), "assets": assets})
    out.sort(key=lambda r: r["published_at"], reverse=True)
    return out


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def note(self, status, sent):
        with open(os.path.join(root, "_log.jsonl"), "a") as f:
            f.write(json.dumps({"path": self.path, "range": self.headers.get("Range", ""),
                                "auth": bool(self.headers.get("Authorization")),
                                "status": status, "sent": sent}) + "\n")

    def reply(self, status, body=b"", headers=None):
        self.send_response(status)
        for name, value in (headers or {}).items():
            self.send_header(name, value)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
        self.note(status, len(body))

    def do_GET(self):
        parts = [unquote(p) for p in urlsplit(self.path).path.split("/") if p]
        if (len(parts) >= 3 and parts[0] == "repos") or parts == ["search", "repositories"]:
            return self.api(parts)
        if len(parts) >= 5 and parts[0] == "raw":
            return self.raw(parts[1:])
        if len(parts) == 6 and parts[2] == "releases" and parts[3] == "download":
            owner, repo, _, _, tag, asset = parts
            if not os.path.isfile(os.path.join(root, owner, repo, tag, asset)):
                return self.reply(404)
            return self.reply(302, headers={"Location": "/cdn/%s/%s/%s/%s?sig=1" % (owner, repo, tag, asset)})
        if len(parts) == 5 and parts[0] == "cdn":
            return self.asset(os.path.join(root, *parts[1:]), parts[4])
        self.reply(404)

    def raw(self, parts):
        owner, repo, tag = parts[:3]
        base = os.path.join(root, owner, repo, tag, "_raw")
        path = os.path.abspath(os.path.join(base, *parts[3:]))
        if not path.startswith(base + os.sep) or not os.path.isfile(path):
            return self.reply(404)
        with open(path, "rb") as f:
            self.reply(200, f.read())

    def answer(self, data):
        self.reply(200, json.dumps(data).encode(), {"Content-Type": "application/json"})

    def search(self):
        query = parse_qs(urlsplit(self.path).query)
        words = query.get("q", [""])[0]
        page = int(query.get("page", ["1"])[0])
        per_page = min(int(query.get("per_page", ["30"])[0]), 100)
        topic = re.search(r"topic:(\S+)", words)
        dates = re.search(r"created:(\S+)\.\.(\S+)", words)
        found = [r for r in repositories() if not r["private"]
                 and (not topic or topic.group(1) in r["topics"])
                 and (not dates or dates.group(1) <= r["created_at"][:10] <= dates.group(2))]
        found.sort(key=lambda r: r["full_name"])
        if page * per_page > 1000 + per_page - 1:
            return self.reply(422, b'{"message": "Only the first 1000 search results are available"}')
        items = found[(page - 1) * per_page:page * per_page][:max(1000 - (page - 1) * per_page, 0)]
        self.answer({"total_count": len(found), "incomplete_results": False, "items": items})

    def api(self, parts):
        for part, status in faults().get("api_status", {}).items():
            if part in self.path:
                return self.reply(status)
        for part, location in faults().get("api_redirect", {}).items():
            if part in self.path:
                return self.reply(302, headers={"Location": location})
        if faults().get("rate_limit"):
            return self.reply(403, b'{"message": "API rate limit exceeded"}',
                              {"X-RateLimit-Remaining": "0", "X-RateLimit-Reset": str(int(time.time()) + 600)})
        if parts[0] == "search":
            return self.search()
        if len(parts) == 3:
            found = repository(parts[1], parts[2])
            return self.answer(found) if found else self.reply(404)
        if parts[3] != "releases":
            return self.reply(404)
        found = releases(parts[1], parts[2])
        if found is None:
            return self.reply(404)
        if len(parts) == 4:
            data = found
        elif parts[4] == "latest":
            data = next((r for r in found if not r["prerelease"]), None)
        elif parts[4] == "tags" and len(parts) == 6:
            data = next((r for r in found if r["tag_name"] == parts[5]), None)
        else:
            data = None
        if data is None:
            return self.reply(404)
        self.answer(data)

    def asset(self, path, name):
        if not os.path.isfile(path):
            return self.reply(404)
        status = faults().get("status", {}).get(name)
        if status:
            return self.reply(status)
        with open(path, "rb") as f:
            data = f.read()
        size = len(data)
        start, end, code = 0, size, 200
        headers = {"Accept-Ranges": "bytes"}
        wanted = self.headers.get("Range", "")
        if wanted.startswith("bytes=") and not faults().get("no_range"):
            first, _, last = wanted[6:].partition("-")
            start = int(first)
            end = min(int(last) + 1, size) if last else size
            if start >= size:
                return self.reply(416, headers={"Content-Range": "bytes */%d" % size})
            code = 206
            headers["Content-Range"] = "bytes %d-%d/%d" % (start, end - 1, size)
        body = data[start:end]
        if body and take("corrupt", name) is not None:
            middle = len(body) // 2
            body = body[:middle] + bytes([body[middle] ^ 0xFF]) + body[middle + 1:]
        drop = take("drop", name)
        self.send_response(code)
        for key, value in headers.items():
            self.send_header(key, value)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if drop:
            body = body[:drop.get("after", 0)]
        sent = 0
        rate = faults().get("rate", 0)
        step = 65536
        try:
            while sent < len(body):
                chunk = body[sent:sent + step]
                self.wfile.write(chunk)
                sent += len(chunk)
                if rate:
                    time.sleep(len(chunk) / rate)
        except (BrokenPipeError, ConnectionResetError):
            self.close_connection = True
        self.note(code, sent)
        if drop:
            self.close_connection = True


server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
server.daemon_threads = True
print("mock GitHub on %d, files in %s" % (port, root), flush=True)
try:
    server.serve_forever()
except KeyboardInterrupt:
    pass
