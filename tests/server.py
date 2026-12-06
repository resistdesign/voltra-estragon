"""Deterministic loopback Voltra-compatible RPC fixture; no cloud credentials."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import time


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.reply(200, {"method": "GET", "path": self.path})

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        args = json.loads(self.rfile.read(length) or b"null")
        route = self.path.split("?")[0].rsplit("/", 1)[-1]
        if route == "fail":
            self.reply(422, {"message": "Invalid item"})
        elif route == "invalid":
            body = b'{"broken":'
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        elif route == "empty":
            self.send_response(204)
            self.end_headers()
        elif route == "slow":
            time.sleep(float(args[1]))
            self.reply(200, args[0])
        elif route == "profile":
            self.reply(200, {"name": "Sample Explorer", "id": "profile-1"})
        else:
            self.reply(200, {
                "route": route, "args": args,
                "authorization": self.headers.get("Authorization")
            })

    def reply(self, status, value):
        body = json.dumps(value).encode()
        try:
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            # A cancelled HTTPRequest is an expected client behavior.
            pass


if __name__ == "__main__":
    port = int(os.environ.get("VOLTRA_TEST_PORT", "18765"))
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    print(f"VOLTRA_FIXTURE_READY {port}", flush=True)
    server.serve_forever()
