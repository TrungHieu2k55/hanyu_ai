"""Serve a compiled Flutter web build on the dev OAuth origin, loopback only."""
import argparse
import gzip
import io
import mimetypes
import webbrowser
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote, urlsplit


class FlutterFiles(SimpleHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, format, *args):
        # OAuth redirect URLs can contain one-time codes.
        pass

    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        self.send_header("X-Content-Type-Options", "nosniff")
        super().end_headers()

    def list_directory(self, path):
        self.send_error(404)

    def send_head(self):
        path = unquote(urlsplit(self.path).path)
        root = Path(self.directory)
        target = Path(self.translate_path(self.path)).resolve()
        if (
            not target.is_relative_to(root)
            or any(part.startswith(".") for part in path.split("/"))
            or target.suffix in {".map", ".log", ".env"}
        ):
            self.send_error(404)
            return None
        if not target.is_file() or target.suffix not in {".wasm", ".js", ".mjs", ".json", ".ttf", ".otf"}:
            return super().send_head()
        info = target.stat()
        accepts = self.headers.get("Accept-Encoding", "").lower().split(",")
        zipped = any(enc.strip() == "gzip" for enc in accepts)
        tag = f'"{info.st_mtime_ns:x}-{info.st_size:x}-{int(zipped)}"'
        if tag == self.headers.get("If-None-Match"):
            self.send_response(304)
            self.send_header("ETag",tag)
            self.send_header("Vary","Accept-Encoding")
            self.end_headers()
            return None
        if not zipped:
            source = target.open("rb")
            length = info.st_size
        else:
            key = (target, tag)
            compressed = self.server.compressed.get(key)
            if compressed is None:
                compressed = gzip.compress(target.read_bytes(), compresslevel=6)
                self.server.compressed[key] = compressed
            source = io.BytesIO(compressed)
            length = len(compressed)
        self.send_response(200)
        self.send_header("Content-Type", self.guess_type(str(target)))
        self.send_header("Content-Length", str(length))
        self.send_header("Vary","Accept-Encoding")
        self.send_header("ETag",tag)
        if zipped:
            self.send_header("Content-Encoding", "gzip")
        self.end_headers()
        return source


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("--port",type=int,default=5173)
    parser.add_argument("--open", action="store_true")
    args = parser.parse_args()
    folder = args.root.resolve()
    if not all((folder / name).is_file() for name in ("index.html", "main.dart.js", "flutter_bootstrap.js")):
        parser.error("Expected a compiled Flutter web directory")
    mimetypes.add_type("application/wasm", ".wasm")
    mimetypes.add_type("text/javascript", ".mjs")
    handler = partial(FlutterFiles, directory=str(folder))
    with ThreadingHTTPServer(("127.0.0.1", args.port), handler) as server:
        server.compressed = {}
        url = f"http://localhost:{args.port}/"
        print(f"Hanyu AI web ready: {url}",flush=True)
        if args.open:
            webbrowser.open(url)
        server.serve_forever()


if __name__ == "__main__":
    main()
