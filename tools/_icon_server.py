#!/usr/bin/env python3
"""Temporary localhost receiver: Brave page POSTs fetched type-icon PNGs
here; writes them to assets/types/<name>.png (normalized via PIL)."""
import io
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from PIL import Image
from urllib.parse import urlparse, parse_qs

OUT = "assets/types"
os.makedirs(OUT, exist_ok=True)


class H(BaseHTTPRequestHandler):
    def _cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "*")

    def do_OPTIONS(self):
        self.send_response(204)
        self._cors()
        self.end_headers()

    def do_POST(self):
        q = parse_qs(urlparse(self.path).query)
        name = (q.get("n") or ["icon"])[0]
        if not name.replace("_", "").isalnum():
            self.send_response(400); self.end_headers(); return
        length = int(self.headers.get("Content-Length", 0))
        data = self.rfile.read(length)
        try:
            im = Image.open(io.BytesIO(data)).convert("RGBA")
            im.save(os.path.join(OUT, name + ".png"))
            self.send_response(200); self._cors(); self.end_headers()
            self.wfile.write(b"ok " + name.encode())
        except Exception as e:
            self.send_response(500); self._cors(); self.end_headers()
            self.wfile.write(str(e).encode())

    def do_GET(self):
        self.send_response(200); self.end_headers(); self.wfile.write(b"icon receiver")

    def log_message(self, *a):
        pass


ThreadingHTTPServer(("127.0.0.1", 8977), H).serve_forever()
