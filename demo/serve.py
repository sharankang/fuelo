"""Static server for the Fuelo demo build.

Two things the stdlib one-liner gets wrong for a demo:

Threading. `python3 -m http.server` handles one request at a time. Chrome opens
several connections per page and keeps them alive, so a second tab, a second
browser, or the service worker fetching in the background can leave the app
half loaded and unresponsive to clicks.

Caching. A release build registers a service worker that caches aggressively. A
browser that saw an older build on this port keeps serving it, which looks like
fixed bugs coming back from the dead. Everything here is served no-store, and
serve.sh replaces the service worker with one that unregisters itself.
"""

from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import sys


class Handler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-store, must-revalidate")
        self.send_header("Pragma", "no-cache")
        self.send_header("Expires", "0")
        super().end_headers()

    def log_message(self, fmt, *args):
        # Keep the console quiet apart from real problems, the demo operator
        # does not need a line per asset.
        status = str(args[1]) if len(args) > 1 else ""
        if status.startswith(("4", "5")):
            sys.stderr.write("%s %s\n" % (self.path, status))


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8080
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
