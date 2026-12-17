"""Preview a posh.games web package on localhost the way players get it (web-package skill).

Two servers, like the real thing:

- the site, on --port (8080): the launcher (templates/launcher.html) at /play/<slug>/, as the landing site serves it
  at https://posh.games/play/<slug>/;
- the builds, on --builds-port (8081): the package folder under /<slug>/, as R2 serves it at
  https://play.posh.games/<slug>/. Files ending in .br are sent with Content-Encoding: br and the content type of the
  file inside, folders aren't served, and CORS allows only the site's origin, as the bucket's CORS policy does.

Being on another port makes the builds another origin, so a missing CORS header fails here as it would live.
Nothing is cached, so a new package shows on reload.

    python .agents/skills/web-package/scripts/serve_web.py                       # Builds/WebPackage/<slug> of this repo
    python .agents/skills/web-package/scripts/serve_web.py Builds/WebPackage/my-game --port 8090

Then open http://127.0.0.1:8080/play/<slug>/ (the script prints it). Stop it with Ctrl+C.
"""
import argparse
import functools
import html
import http.server
import json
import mimetypes
import pathlib
import sys
import threading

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
LAUNCHER = pathlib.Path(__file__).resolve().parent.parent / "templates" / "launcher.html"


def content_headers(name):
    """(content type, content encoding or None) for a file name, looking inside .br/.gz."""
    path = pathlib.PurePosixPath(name.lower())
    encoding = ENCODINGS.get(path.suffix)
    if encoding:
        path = path.with_suffix("")
    kind = TYPES.get(path.suffix) or mimetypes.guess_type(path.name)[0] or "application/octet-stream"
    return kind, encoding


class Quiet:
    def log_message(self, format, *args):
        # Only failures: a game load is a few hundred requests.
        if len(args) > 1 and str(args[1])[:1] in "45":
            super().log_message(format, *args)


class BuildsHandler(Quiet, http.server.SimpleHTTPRequestHandler):
    """The package folder under /<slug>/, like R2 behind its custom domain."""

    slug = ""
    site_origin = ""

    def route(self):
        path, _, query = self.path.partition("?")
        if not path.startswith(f"/{self.slug}/"):
            return False
        self.path = path[len(self.slug) + 1:] + ("?" + query if query else "")
        return pathlib.Path(self.translate_path(self.path)).is_file()

    def send_routed(self, head):
        if not self.route():
            self.send_error(404, "No such object")
        elif head:
            super().do_HEAD()
        else:
            super().do_GET()

    def do_GET(self):
        self.send_routed(head=False)

    def do_HEAD(self):
        self.send_routed(head=True)

    def do_OPTIONS(self):
        self.send_response(204 if self.headers.get("Origin") == self.site_origin else 403)
        self.end_headers()

    def guess_type(self, path):
        return content_headers(str(path))[0]

    def end_headers(self):
        _, encoding = content_headers(self.path.split("?", 1)[0])
        if encoding:
            self.send_header("Content-Encoding", encoding)
        self.send_header("Cache-Control", "no-store")
        if self.headers.get("Origin") == self.site_origin:
            self.send_header("Access-Control-Allow-Origin", self.site_origin)
            self.send_header("Access-Control-Allow-Methods", "GET, HEAD")
            self.send_header("Vary", "Origin")
        super().end_headers()


class SiteHandler(Quiet, http.server.BaseHTTPRequestHandler):
    """The launcher at /play/<slug>/, like the landing site."""

    slug = ""
    builds_url = ""
    folder = None

    def page(self):
        try:
            title = json.loads((self.folder / "latest.json").read_text(encoding="utf-8")).get("title") or self.slug
        except (OSError, ValueError):
            title = self.slug
        text = LAUNCHER.read_text(encoding="utf-8")
        for token, value in (("__SLUG__", self.slug), ("__BUILDS__", self.builds_url), ("__TITLE__", title)):
            text = text.replace(token, html.escape(value, quote=True))
        return text.encode("utf-8")

    def respond(self, head):
        path = self.path.split("?", 1)[0]
        play = f"/play/{self.slug}/"
        if path in ("/", "/play", "/play/", play.rstrip("/")):
            self.send_response(302)
            self.send_header("Location", play)
            self.end_headers()
            return
        if path != play:
            self.send_error(404, "Not the launcher: open " + play)
            return
        body = self.page()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        if not head:
            self.wfile.write(body)

    def do_GET(self):
        self.respond(head=False)

    def do_HEAD(self):
        self.respond(head=True)


class Server(http.server.ThreadingHTTPServer):
    # On Windows SO_REUSEADDR lets a second server share a port that is in use, and an old preview would keep
    # answering. Fail instead.
    allow_reuse_address = sys.platform != "win32"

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


def listen(port, handler, what):
    try:
        return Server(("127.0.0.1", port), handler)
    except OSError as e:
        sys.exit(f"ERROR can't listen on port {port} for the {what} ({e}): pass a free one")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("folder", nargs="?", help="the package folder (holds latest.json and build/)")
    parser.add_argument("--port", type=int, default=8080, help="the site with the launcher (default 8080)")
    parser.add_argument("--builds-port", type=int, help="the builds, R2's side (default: --port + 1)")
    args = parser.parse_args()
    builds_port = args.builds_port or args.port + 1

    folder = pathlib.Path(args.folder).resolve() if args.folder else find_package()
    try:
        latest = json.loads((folder / "latest.json").read_text(encoding="utf-8"))
        slug = latest["slug"]
    except (OSError, ValueError, KeyError) as e:
        sys.exit(f"ERROR {folder} has no readable latest.json with a slug ({e}): make the package first (New-WebPackage.ps1)")
    if not LAUNCHER.is_file():
        sys.exit(f"ERROR the launcher template is missing ({LAUNCHER}): reinstall the web-package skill")

    site_origin = f"http://127.0.0.1:{args.port}"
    builds_url = f"http://127.0.0.1:{builds_port}/"
    BuildsHandler.slug, BuildsHandler.site_origin = slug, site_origin
    SiteHandler.slug, SiteHandler.builds_url, SiteHandler.folder = slug, builds_url, folder

    builds = listen(builds_port, functools.partial(BuildsHandler, directory=str(folder)), "builds")
    site = listen(args.port, SiteHandler, "site")
    threading.Thread(target=builds.serve_forever, daemon=True).start()
    print(f"Serving {folder} (build {latest.get('build')})")
    print(f"Play:        {site_origin}/play/{slug}/")
    print(f"latest.json: {builds_url}{slug}/latest.json")
    print("Ctrl+C stops it.", flush=True)
    try:
        site.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
