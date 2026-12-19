"""Serve the UI fixtures and a session cookie set without navigating."""
import sys
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from threading import Event


class Fixtures(SimpleHTTPRequestHandler):
    # The icon test uses the loopback IP. Other tests visit localhost.
    icon_requested = Event()

    def do_GET(self):
        if self.headers.get("Host", "").startswith("127.0.0.1:"):
            if self.path == "/icon-check":
                self.icon_requested.clear()
                self.path = "/page-one.html"
            elif self.path in ("/apple-touch-icon.png", "/favicon.ico"):
                self.icon_requested.set()
            elif self.path == "/icon-requested":
                self.send_response(200)
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                self.wfile.write(b"yes" if self.icon_requested.wait(2) else b"no")
                return
        if self.path == "/suggest?q=fern":
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(b'["fern",["fern care","fern types"]]')
            return
        if self.path not in ("/session", "/sign-in"):
            return super().do_GET()
        signed_in = "eden_fixture=work" in self.headers.get("Cookie", "").split("; ")
        self.send_response(200)
        if self.path == "/sign-in":
            self.send_header("Set-Cookie", "eden_fixture=work; HttpOnly; Path=/; SameSite=Lax")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Type", "text/plain")
        self.end_headers()
        self.wfile.write(b"Signed in" if signed_in else b"Signed out")


if __name__ == "__main__":
    handler = partial(Fixtures, directory="UITests/Fixtures")
    ThreadingHTTPServer((sys.argv[1], int(sys.argv[2])), handler).serve_forever()
