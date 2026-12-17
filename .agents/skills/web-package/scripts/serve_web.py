"""Serve a posh.games web package on localhost the way R2 serves it (web-package skill).

The package is served under /<slug>/, as on https://play.posh.games, and the game page also at /<slug> and
/<slug>/ (r2-publish uploads it under those keys too). Folders aren't served as pages, because R2 doesn't do that.
Files ending in .br are sent with Content-Encoding: br and the content type of the file inside, so the browser
decompresses them itself. Nothing is cached, so a new package shows on reload.

    python .agents/skills/web-package/scripts/serve_web.py                       # Builds/WebPackage/<slug> of this repo
    python .agents/skills/web-package/scripts/serve_web.py Builds/WebPackage/my-game --port 8090

Then open http://127.0.0.1:8080/<slug> (the script prints it). Stop it with Ctrl+C.
"""
import argparse
import functools
import http.server
import json
import mimetypes
import pathlib
import sys

TYPES = {
    ".html": "text/html; charset=utf-8",
    ".js": "application/javascript",
    ".wasm": "application/wasm",
    ".data": "application/octet-stream",
    ".json": "application/json",
    ".css": "text/css",
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".webp": "image/webp",
    ".ico": "image/x-icon",
    ".svg": "image/svg+xml",
}
ENCODINGS = {".br": "br", ".gz": "gzip"}


def content_headers(name):
    """(content type, content encoding or None) for a file name, looking inside .br/.gz."""
    path = pathlib.PurePosixPath(name.lower())
    encoding = ENCODINGS.get(path.suffix)
    if encoding:
        path = path.with_suffix("")
    kind = TYPES.get(path.suffix) or mimetypes.guess_type(path.name)[0] or "application/octet-stream"
    return kind, encoding


class Handler(http.server.SimpleHTTPRequestHandler):
    slug = ""

    def route(self):
        """Map the request onto the package folder like R2 maps it onto keys. False when there is no such object."""
        path, _, query = self.path.partition("?")
        if path == "/":
            return "redirect"
        if path in (f"/{self.slug}", f"/{self.slug}/"):
            self.path = "/web/index.html"
            return True
        if not path.startswith(f"/{self.slug}/"):
            return False
        self.path = path[len(self.slug) + 1:] + ("?" + query if query else "")
        return pathlib.Path(self.translate_path(self.path)).is_file()

    def send_routed(self, head):
        found = self.route()
        if found == "redirect":
            self.send_response(302)
            self.send_header("Location", f"/{self.slug}")
            self.end_headers()
        elif not found:
            self.send_error(404, "No such object")
        elif head:
            super().do_HEAD()
        else:
            super().do_GET()

    def do_GET(self):
        self.send_routed(head=False)

    def do_HEAD(self):
        self.send_routed(head=True)

    def guess_type(self, path):
        return content_headers(str(path))[0]

    def end_headers(self):
        _, encoding = content_headers(self.path.split("?", 1)[0])
        if encoding:
            self.send_header("Content-Encoding", encoding)
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


class Server(http.server.ThreadingHTTPServer):
    def handle_error(self, request, client_address):
        # A reload or a closed tab aborts downloads in flight; that's not worth a traceback.
        if isinstance(sys.exc_info()[1], (ConnectionAbortedError, ConnectionResetError, BrokenPipeError)):
            return
        super().handle_error(request, client_address)


def find_package():
    here = pathlib.Path.cwd()
    for folder in [here, *here.parents]:
        manifest = folder / "game-manifest.json"
        if manifest.is_file():
            slug = json.loads(manifest.read_text(encoding="utf-8")).get("slug")
            return folder / "Builds" / "WebPackage" / str(slug)
    sys.exit("ERROR no game-manifest.json here or above: pass the package folder")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("folder", nargs="?", help="the package folder (holds game.json and web/)")
    parser.add_argument("--port", type=int, default=8080)
    args = parser.parse_args()

    folder = pathlib.Path(args.folder).resolve() if args.folder else find_package()
    if not (folder / "web" / "index.html").is_file():
        sys.exit(f"ERROR {folder} has no web/index.html: make the package first (New-WebPackage.ps1)")

    try:
        Handler.slug = json.loads((folder / "game.json").read_text(encoding="utf-8"))["slug"]
    except (OSError, ValueError, KeyError) as e:
        sys.exit(f"ERROR {folder} has no readable game.json with a slug ({e}): make the package again")
    handler = functools.partial(Handler, directory=str(folder))
    try:
        server = Server(("127.0.0.1", args.port), handler)
    except OSError as e:
        sys.exit(f"ERROR can't listen on port {args.port} ({e}): pass --port with a free one")
    print(f"Serving {folder}")
    print(f"Play:      http://127.0.0.1:{args.port}/{Handler.slug}")
    print(f"game.json: http://127.0.0.1:{args.port}/{Handler.slug}/game.json")
    print("Ctrl+C stops it.", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
