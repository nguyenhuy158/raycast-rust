import json
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MODEL = "fixture-writer"
QUESTION = "What are the steps for a local release?"
ANSWER = ["Build the app. ", "Run the checks. ", "Verify the release."]


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def json_response(self, value):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(json.dumps(value).encode())

    def do_GET(self):
        assert self.path == "/api/tags"
        self.json_response({"models": [{"name": MODEL}, {"name": "alias"}, {"name": "writer:cloud"}]})

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path == "/api/show":
            details = {"details": {"format": "gguf"}, "capabilities": ["completion"]}
            if body["model"] == "alias":
                details["remote_model"] = "writer:cloud"
            self.json_response(details)
            return
        assert self.path == "/api/chat" and body["model"] == MODEL
        message, = body["messages"]
        assert body == {"model": MODEL, "messages": [{"role": "user", "content": message["content"]}], "stream": True}
        question = message["content"]
        if question == "redirect":
            self.send_response(307)
            self.send_header("Location", "/unexpected")
            self.end_headers()
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/x-ndjson")
        self.end_headers()
        frames = [{"message": {"content": text}, "done": False} for text in ANSWER]
        if question == "incomplete":
            frames = frames[:1]
        elif question == "error":
            frames = [{"error": "Fixture generation error"}]
        else:
            assert question in (QUESTION, "stop")
            frames.append({"done": True})
        for frame in frames:
            try:
                self.wfile.write(json.dumps(frame).encode() + b"\n")
                self.wfile.flush()
            except (BrokenPipeError, ConnectionResetError):
                return
            time.sleep(0.25 if question == "stop" else 0.04)


with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    subprocess.run([*sys.argv[1:], str(server.server_port)], check=True, timeout=40)
