"""A stand-in for an OpenAI-compatible chat API (Groq, OpenRouter, Ollama) so the language-model path can be tested without a key.

    python stub_llm.py 9001            # then:  python app/server.py --port 8001 --llm --base-url http://127.0.0.1:9001 --llm-model stub --api-key-env STUB_KEY
Switch behaviour while it runs:  curl -X POST localhost:9001/_mode -d '{"mode":"bad"}'
Modes: good (a grounded draft that passes the claim checker), bad (invents a body part, must be rejected), slow (never answers in time),
error (HTTP 500), limit (HTTP 429 with a long wait), empty (blank reply). Requests are counted at GET /_stats.
"""
import json, re, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

STATE = {"mode": "good", "calls": 0, "last_prompt": ""}

def draft(prompt, mode):
    items = json.loads(prompt.split("FINDINGS:\n", 1)[1]) if "FINDINGS:\n" in prompt else []
    parts = []
    for it in items:
        if it["status"] == "error":
            a = it["advice"]; a = a[0].upper() + a[1:]
            where = next((q for q in it.get("you_may_quote", []) if q.startswith("around")), None)
            parts.append((f"Next time, {it['advice']}, most clearly {where}. [{it['id']}]" if where else f"Next time, {it['advice']}. [{it['id']}]") if mode == "good" else f"Your left shoulder dropped, so {it['advice']}. [{it['id']}]")
        elif it["status"] == "ok":
            parts.append(f"Good: {it['advice']}. [{it['id']}]")
    return (" ".join(parts) + (" Keep it up!" if parts else "Keep it up!")).strip()

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def _json(self, code, obj, extra=None):
        b = json.dumps(obj).encode(); self.send_response(code); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(b)))
        for k, v in (extra or {}).items(): self.send_header(k, v)
        self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        self._json(200, {k: v for k, v in STATE.items() if k != "last_prompt"} if self.path == "/_stats" else {"data": [{"id": "stub"}]})
    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0); body = json.loads(self.rfile.read(n) or b"{}")
        if self.path == "/_mode": STATE["mode"] = body["mode"]; STATE["calls"] = 0; return self._json(200, STATE)
        STATE["calls"] += 1; mode = STATE["mode"]; msgs = body.get("messages", []); STATE["last_prompt"] = msgs[-1]["content"] if msgs else ""
        if mode == "slow": time.sleep(60)
        if mode == "error": return self._json(500, {"error": {"message": "stub internal error"}})
        if mode == "limit": return self._json(429, {"error": {"message": "Rate limit reached for model (TPD): try again in 59m"}}, {"retry-after": "3600"})
        text = "" if mode == "empty" else draft(STATE["last_prompt"], mode)
        self._json(200, {"choices": [{"message": {"role": "assistant", "content": text}}]})

if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1]) if len(sys.argv) > 1 else 9001), H).serve_forever()
