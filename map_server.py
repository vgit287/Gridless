#!/usr/bin/env python3
"""Serve the offline Protomaps viewer and PMTiles on 127.0.0.1 with HTTP Range support."""
import os, sys, argparse
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler

class RangeHandler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Access-Control-Allow-Origin", "*")
        super().end_headers()

    def send_head(self):
        path = self.translate_path(self.path)
        if os.path.isdir(path):
            return super().send_head()
        if not os.path.exists(path) or not os.path.isfile(path):
            self.send_error(404, "File not found")
            return None
        rng = self.headers.get("Range")
        size = os.path.getsize(path)
        ctype = self.guess_type(path)
        if not rng or not rng.startswith("bytes="):
            f = open(path, "rb")
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(size))
            self.end_headers()
            return f
        spec = rng.split("=", 1)[1].split(",")[0].strip()
        start_s, _, end_s = spec.partition("-")
        try:
            if start_s == "":
                length = int(end_s)
                start = max(size - length, 0)
                end = size - 1
            else:
                start = int(start_s)
                end = int(end_s) if end_s else size - 1
        except ValueError:
            self.send_error(400, "Bad Range")
            return None
        if start >= size or start < 0:
            self.send_response(416)
            self.send_header("Content-Range", f"bytes */{size}")
            self.end_headers()
            return None
        end = min(end, size - 1)
        f = open(path, "rb")
        f.seek(start)
        self.send_response(206)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.send_header("Content-Length", str(end - start + 1))
        self.end_headers()
        self._range = (start, end)
        return f

    def copyfile(self, source, outputfile):
        rng = getattr(self, "_range", None)
        if not rng:
            return super().copyfile(source, outputfile)
        start, end = rng
        remaining = end - start + 1
        while remaining > 0:
            chunk = source.read(min(1024 * 256, remaining))
            if not chunk:
                break
            outputfile.write(chunk)
            remaining -= len(chunk)

def main():
    ap = argparse.ArgumentParser()
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from offline_config import offline_base
    ap.add_argument("--root", default=os.path.join(offline_base(), "maps"))
    ap.add_argument("--port", type=int, default=8090)
    args = ap.parse_args()
    os.chdir(args.root)
    httpd = ThreadingHTTPServer(("127.0.0.1", args.port), RangeHandler)
    print(f"map viewer: http://127.0.0.1:{args.port}/viewer/", flush=True)
    httpd.serve_forever()

if __name__ == "__main__":
    main()
