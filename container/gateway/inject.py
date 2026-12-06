#!/usr/bin/env python3
"""Host-side model broker. The agent talks to this process and never sees the key.

Routes (first match):
  /home-inference/...      -> $HOME_INFERENCE_UPSTREAM      key $HOME_INFERENCE_KEY_FILE
  /anthropic/...  -> $ANTHROPIC_UPSTREAM  key $ANTHROPIC_KEY_FILE
  /openai/...     -> $OPENAI_UPSTREAM     key $OPENAI_KEY_FILE
  /company/...    -> $COMPANY_UPSTREAM    key $COMPANY_KEY_FILE
  anything else   -> $UPSTREAM_BASE       key $KEY_FILE

The client's Authorization header is discarded. Outbound calls honour HTTP(S)_PROXY
so this process can sit on an internal network and still reach an allowlisted upstream.
"""
from __future__ import annotations

import os
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen


def load_key(path: str | None) -> str:
    if not path:
        return ""
    try:
        return open(path, "r", encoding="utf-8").read().strip()
    except OSError:
        return ""


def routes_from_env():
    spec = [
        ("/home-inference", "HOME_INFERENCE_UPSTREAM", "HOME_INFERENCE_KEY_FILE"),
        ("/anthropic", "ANTHROPIC_UPSTREAM", "ANTHROPIC_KEY_FILE"),
        ("/openai", "OPENAI_UPSTREAM", "OPENAI_KEY_FILE"),
        ("/company", "COMPANY_UPSTREAM", "COMPANY_KEY_FILE"),
    ]
    out = []
    for prefix, up, key in spec:
        upstream = os.environ.get(up, "").strip()
        if upstream:
            out.append((prefix, upstream.rstrip("/"), os.environ.get(key, "")))
    default_up = os.environ.get("UPSTREAM_BASE", "").strip().rstrip("/")
    default_key = os.environ.get("KEY_FILE", "")
    return out, (default_up, default_key)


def resolve(path: str, routes, default):
    for prefix, upstream, keyfile in routes:
        if path == prefix or path.startswith(prefix + "/"):
            rest = path[len(prefix):]
            if not rest.startswith("/"):
                rest = "/" + rest
            return upstream + rest, keyfile
    upstream, keyfile = default
    if not upstream:
        return "", ""
    if not path.startswith("/"):
        path = "/" + path
    return upstream + path, keyfile


class Handler(BaseHTTPRequestHandler):
    routes, default = routes_from_env()

    def log_message(self, fmt, *args):
        # Never log headers: they would have contained a key if we had forwarded one.
        sys.stderr.write("gateway %s %s\n" % (self.command, self.path.split("?", 1)[0]))

    def _proxy(self):
        url, keyfile = resolve(self.path, self.routes, self.default)
        if not url:
            body = b'{"error":"no upstream configured"}'
            self.send_response(502)
            self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        length = int(self.headers.get("content-length", "0") or 0)
        data = self.rfile.read(length) if length else None
        key = load_key(keyfile)
        req = Request(url, data=data, method=self.command)
        ctype = self.headers.get("content-type")
        if ctype:
            req.add_header("content-type", ctype)
        if key:
            req.add_header("authorization", "Bearer " + key)
        try:
            with urlopen(req, timeout=120) as resp:
                payload = resp.read()
                self.send_response(resp.status)
                ct = resp.headers.get("content-type", "application/json")
                self.send_header("content-type", ct)
                self.send_header("content-length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)
        except HTTPError as e:
            payload = e.read()
            self.send_response(e.code)
            self.send_header("content-type", e.headers.get("content-type", "application/json"))
            self.send_header("content-length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
        except URLError as e:
            payload = ('{"error":"%s"}' % str(e.reason).replace('"', "'")).encode()
            self.send_response(502)
            self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

    def do_GET(self):
        self._proxy()

    def do_POST(self):
        self._proxy()

    def do_PUT(self):
        self._proxy()


def main():
    port = int(os.environ.get("GATEWAY_PORT", "8080"))
    ThreadingHTTPServer(("0.0.0.0", port), Handler).serve_forever()


if __name__ == "__main__":
    main()
