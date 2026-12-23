#!/usr/bin/env python3
"""Serve one real conversation as if its turn were still being written, so a long chat can be measured
again and again without an agent running or a word reaching the chat.

    BRIDGE_PASSWORD=... scripts/replay-chat.py <session id> [--port 4199] [--rate 20]
        [--bridge http://127.0.0.1:4098] [--file conversation.json]

The conversation is read from the bridge once, at the start, or from --file, and held in memory. Its
own two routes are answered here with an answer that grows by --rate words a second; every other GET
goes to the real bridge, and nothing but GET is let through. Point a bench build at it with
TAILSCODE_HOST, TAILSCODE_PASSWORD and TAILSCODE_OPEN_SESSION, beside TAILSCODE_TRACE_RISE=1 for what a
word costs or TAILSCODE_SCROLL_BENCH=chat:4:3000:here for how the page moves."""
import argparse
import base64
import gzip
import json
import os
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

options = argparse.ArgumentParser(description="Serve one conversation with an answer that keeps growing")
options.add_argument("session")
options.add_argument("--port", type=int, default=4199)
options.add_argument("--rate", type=float, default=20)
options.add_argument("--bridge", default="http://127.0.0.1:4098")
options.add_argument("--file")
options = options.parse_args()

ID = options.session
REAL = options.bridge
AUTH = "Basic " + base64.b64encode(("claude:" + os.environ["BRIDGE_PASSWORD"]).encode()).decode()
WORDS = "Checked the library sweep again and the row heights hold while the page moves under it. ".split(" ")


def conversation():
    """The conversation as the bridge tells it, with its last turn open."""
    if options.file:
        with open(options.file) as held:
            told = json.load(held)
    else:
        request = urllib.request.Request(REAL + "/sessions/" + ID, headers={"Authorization": AUTH})
        with urllib.request.urlopen(request, timeout=120) as answer:
            told = json.load(answer)
    told["active"] = told["turnOpen"] = True
    return gzip.compress(json.dumps(told).encode(), 4)


frozen = conversation()


def stream(write):
    """Write an answer a word at a time for as long as somebody reads, a new message every 200 words."""
    send = lambda o: write(b"data: " + json.dumps(o).encode() + b"\n\n")
    send({"type": "status", "status": "running"})
    turn, n = 0, 0
    while True:
        mid = "hitch-%d-%d" % (int(time.time()), turn)
        send({"type": "message", "message": {"id": mid, "role": "assistant", "createdAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "parts": [{"kind": "text", "text": "Reading"}]}})
        for k in range(200):
            send({"type": "delta", "messageID": mid, "delta": " " + WORDS[n % len(WORDS)]})
            n += 1
            time.sleep(1 / options.rate)
        turn += 1


class Replay(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def answer(self, code, body, kind="application/json", extra=()):
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        for k, v in extra:
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def push(self, bytes):
        self.wfile.write(bytes)
        self.wfile.flush()

    def refuse(self):
        n = int(self.headers.get("Content-Length") or 0)
        if n:
            self.rfile.read(n)
        self.answer(404, b"{}")

    do_POST = do_PATCH = do_PUT = do_DELETE = refuse

    def do_GET(self):
        if self.headers.get("Authorization") != AUTH:
            return self.answer(401, b"{}")
        path = self.path.split("?")[0]
        if path == "/sessions/" + ID:
            return self.answer(200, frozen, extra=[("Content-Encoding", "gzip")])
        if path == "/sessions/" + ID + "/events":
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Connection", "close")
            self.end_headers()
            try:
                stream(self.push)
            except OSError:
                self.close_connection = True
            return
        if path in ("/stream", "/events", "/peers"):
            return self.answer(404, b"{}")
        request = urllib.request.Request(REAL + self.path, headers={"Authorization": AUTH})
        try:
            with urllib.request.urlopen(request, timeout=20) as r:
                body, kind = r.read(), r.headers.get("Content-Type", "application/json")
        except urllib.error.HTTPError as e:
            return self.answer(e.code, b"{}")
        except OSError:
            return self.answer(502, b"{}")
        if path == "/status":
            body = json.dumps(json.loads(body) | {"proto": 1}).encode()
        self.answer(200, body, kind)


ThreadingHTTPServer(("0.0.0.0", options.port), Replay).serve_forever()
