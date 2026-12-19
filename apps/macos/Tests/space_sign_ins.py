#!/usr/bin/env python3
"""A hidden probe checks the Sign-ins menu against a local site.

Shared cookies survive a space leaving and rejoining. Clearing the space's
own cookies also drops session storage and leaves profile history intact.
Run with python3 Tests/space_sign_ins.py after building the Mac app.
"""
import json
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("space-signins")


class Site(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?")[0]
        sent = self.headers.get("Cookie") or ""
        headers = [("Content-Type", "text/html"), ("Cache-Control", "no-store")]
        if path == "/login":
            headers.append(("Set-Cookie", "probe_space=made-up; Path=/; Max-Age=3600"))
            body = "<!doctype html><title>login</title><p>signed in"
        elif path == "/who":
            body = (f"<!doctype html><title>who</title><script>"
                    f"window.sent = {json.dumps(sent)}; window.loadedAt = Date.now();</script><p>who")
        else:
            body = f"<!doctype html><title>{path.strip('/')}</title><p>{path}"
        data = body.encode()
        self.send_response(200)
        for key, value in headers: self.send_header(key, value)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *a): pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Site)
threading.Thread(target=srv.serve_forever, daemon=True).start()
SITE = f"http://127.0.0.1:{srv.server_port}"

STATE = "JSON.stringify({sent: window.sent || '', cookie: document.cookie, at: window.loadedAt || 0})"


def space(**request):
    return sv.cmd({"do": "space", **request})


def saved():
    return {s["name"]: s for s in json.load(open(f"{sv.SUPPORT}/spaces.json"))}


def info(name):
    return next(s for s in space()["spaces"] if s["name"] == name)


def tab(url):
    tabs = sv.cmd({"do": "tabs"})["tabs"]
    return next((t["id"] for t in tabs if t["url"].endswith(url)), None)


def page_state(id):
    """What the page was sent, what it reads, and when it was loaded."""
    for _ in range(40):
        try:
            got = json.loads(sv.ev(id, STATE) or "null")
        except Exception:
            got = None
        if got and got["at"]:
            return got
        time.sleep(0.25)
    return None


def wait_for_cookie(id, present, after=0):
    """A page loaded again after `after`, with the probe cookie or without."""
    for _ in range(80):
        got = page_state(id)
        if got and got["at"] > after:
            has = "probe_space" in got["cookie"]
            if has == present:
                return got
        time.sleep(0.25)
    return None


def main():
    t = sv.T()
    try:
        sv.setup(spaces=True)
        sv.launch()
        login = sv.sp("open", url=f"{SITE}/login")["resultID"]
        for _ in range(40):
            if "probe_space" in (sv.ev(login, "document.cookie") or ""):
                break
            time.sleep(0.25)
        t.ok("Personal signs in to the local site", "probe_space" in (sv.ev(login, "document.cookie") or ""))

        st = space()
        menu = {item["title"]: item for item in st["menu"]}
        t.ok("the space's menu carries Sign-ins", "Sign-ins" in menu, list(menu))
        t.ok("with Signed In and Signed Out under it",
             menu.get("Sign-ins", {}).get("submenu") ==
             ["Signed In with Your Other Spaces", "Signed Out, with Its Own Cookies"], menu.get("Sign-ins"))

        space(action="new", name="Work")
        time.sleep(0.6)
        who = sv.sp("open", url=f"{SITE}/who")["resultID"]
        first = wait_for_cookie(who, True)
        t.ok("a new space starts signed in where Personal is", first and "probe_space" in first["sent"], first)
        t.ok("and its store is the shared one", info("Work")["own"] is False, info("Work"))

        # Signed out from the menu: the tab on screen reloads with its own
        # store, and the cookie is not sent.
        space(action="signins", shared=False)
        time.sleep(0.3)
        out = wait_for_cookie(who, False, after=first["at"] if first else 0)
        t.ok("signed out, its tab reloads without the cookie", out and "probe_space" not in out["sent"], out)
        st = info("Work")
        t.ok("the space is signed out, with a store of its own", st["own"] is True and st["shared"] is False, st)
        t.ok("spaces.json says so", saved()["Work"].get("sharesSignIns") is False, saved()["Work"])

        # Clearing the space's own sign-ins leaves it separate.
        menu = {item["title"]: item for item in space()["menu"]}
        t.ok("the separate space offers Clear Sign-ins", "Clear Sign-ins…" in menu["Sign-ins"]["submenu"])
        sv.ev(who, """document.cookie = 'probe_space=alone; Path=/';
                   sessionStorage.setItem('account', 'alone'); localStorage.setItem('account', 'alone'); true""")
        t.ok("the separate space has a session", "probe_space=alone" in (sv.ev(who, "document.cookie") or ""))
        space(action="signins", clear=True)
        cleared = wait_for_cookie(who, False, after=out["at"] if out else 0)
        t.ok("clearing the space reloads without its cookie", cleared and "probe_space" not in cleared["sent"], cleared)
        t.ok("no storage is restored", sv.ev(who, "String(!localStorage.account && !sessionStorage.account)") == "true")
        t.ok("the space still has its own store", info("Work")["own"])

        # Visits still belong to the profile, including after rejoining.
        visit = f"{SITE}/secret"
        sv.sp("open", url=visit, foreground=False)
        for _ in range(40):
            history = sv.cmd({"do": "profile", "action": "history"})["history"]
            if visit in history:
                break
            time.sleep(0.25)
        t.ok("a visit while signed out is in the profile's history", visit in history, history)

        # History batches writes. The probe can force the app to quit, so
        # check that this visit reached disk before testing the relaunch.
        file = Path(sv.SUPPORT) / "history.json"
        until = time.monotonic() + 10
        while True:
            try:
                on_disk = [row["url"] for row in json.loads(file.read_text())]
            except FileNotFoundError:
                on_disk = []
            if visit in on_disk or time.monotonic() >= until:
                break
            time.sleep(0.1)
        t.ok("the visit reached the profile history file", visit in on_disk, on_disk)

        sv.quit()
        time.sleep(1)
        sv.launch()
        time.sleep(1)
        space(action="go", index=2)
        time.sleep(0.5)
        who = tab("/who")
        t.ok("after a relaunch, the space is still signed out", who is not None and info("Work")["own"] is True, info("Work"))
        after = None
        if who:
            sv.cmd({"do": "select", "id": who})
            time.sleep(0.5)
            after = page_state(who)
            t.ok("and its tab is still signed out", after and "probe_space" not in after["sent"], after)

        # Signed back in: the shared cookies come back, and what it kept
        # alone goes.
        space(action="signins", shared=True)
        time.sleep(0.3)
        who = tab("/who")
        back = None
        if who:
            sv.cmd({"do": "select", "id": who})
            back = wait_for_cookie(who, True, after=after["at"] if after else 0)
        t.ok("signed in again, its tab reloads with the cookie", back and "probe_space" in back["sent"], back)
        st = info("Work")
        t.ok("the space shares the others' sign-ins again", st["own"] is False and st["shared"] is True, st)
        t.ok("spaces.json follows", saved()["Work"].get("sharesSignIns") is True, saved()["Work"])

        history = sv.cmd({"do": "profile", "action": "history"})["history"]
        t.ok("profile history survives the switch", visit in history, history)
        space(action="signins", clear=True)
        t.ok("clear cannot erase a shared cookie", who and "probe_space" in (sv.ev(who, "document.cookie") or ""))

        # Personal never changed.
        space(action="go", index=1)
        time.sleep(0.5)
        login = tab("/login")
        if login:
            sv.cmd({"do": "select", "id": login})
            time.sleep(0.5)
        t.ok("Personal stayed signed in", login and "probe_space" in (sv.ev(login, "document.cookie") or ""))
        space(action="signins", shared=False)
        time.sleep(0.4)
        t.ok("the first space cannot be signed out", info("Personal")["own"] is False, info("Personal"))
        t.ok("and spaces.json keeps it as it was", "sharesSignIns" not in saved()["Personal"], saved()["Personal"])
    finally:
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
