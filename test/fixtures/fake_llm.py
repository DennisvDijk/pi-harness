"""Minimal OpenAI-compatible endpoint for container tests: answers every chat completion with
"pong" (streamed), serves deterministic embeddings, and records the Authorization header so the
test can check the key arrived."""
import hashlib, json, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SEEN = "/tmp/fake_llm_auth"

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        body = b'{"ok":true}' if self.path.startswith("/health") else b'{"data":[{"id":"fake-1","object":"model"}]}'
        self.send_response(200); self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def do_POST(self):
        n = int(self.headers.get("content-length", 0)); req = json.loads(self.rfile.read(n) or b"{}")
        with open(SEEN, "w") as f: f.write(self.headers.get("authorization", ""))
        if self.path.endswith("/embeddings"):
            def vec(t):
                h = hashlib.sha256(t.encode()).digest()
                return [b / 255.0 - 0.5 for b in h]
            data = [{"object": "embedding", "index": i, "embedding": vec(t)} for i, t in enumerate(req.get("input", []))]
            body = json.dumps({"object": "list", "data": data, "model": req.get("model")}).encode()
            self.send_response(200); self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(body))); self.end_headers(); self.wfile.write(body); return
        self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
        base = {"id": "c1", "object": "chat.completion.chunk", "created": int(time.time()), "model": req.get("model", "fake-1")}
        for delta, fin in (({"role": "assistant", "content": "pong"}, None), ({}, "stop")):
            chunk = dict(base, choices=[{"index": 0, "delta": delta, "finish_reason": fin}])
            if fin: chunk["usage"] = {"prompt_tokens": 5, "completion_tokens": 1, "total_tokens": 6}
            self.wfile.write(b"data: " + json.dumps(chunk).encode() + b"\n\n"); self.wfile.flush()
        self.wfile.write(b"data: [DONE]\n\n"); self.wfile.flush()

ThreadingHTTPServer(("0.0.0.0", int(sys.argv[1]) if len(sys.argv) > 1 else 8000), H).serve_forever()
