#!/usr/bin/env python3
"""Move Folder to Space in a hidden probe, then quit and reopen Eden."""

import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("pin-folder-space")


def space(**fields):
    return sv.cmd({"do": "space", **fields})


def folder(**fields):
    return sv.cmd({"do": "pinfolder", **fields})


def main():
    t = sv.T()
    try:
        sv.setup(spaces=True)
        sv.launch()
        space(action="new", name="Two")
        first, loose = sv.page("first"), sv.page("loose")
        for tab in (first, loose):
            folder(action="pin", id=tab)
        folder(action="new", name="First", id=first)
        space(action="go", index=1)
        a, b, c, solo = (sv.page(name) for name in ("alpha", "beta", "gamma", "solo"))
        stay = sv.page("stays")
        for tab in (a, b, c, solo):
            folder(action="pin", id=tab)
        work = folder(action="new", name="Work", id=a)["made"]
        folder(action="move", id=c, folder="Work")
        folder(action="move", id=b, folder="Work")
        folder(action="new", name="Keep", id=solo)
        sv.sp("select", id=b)
        folder(action="fold", name="Work")

        moved = sv.cmd({"do": "tospace", "pinFolder": "Work", "index": 2})
        state = sv.sp("state")
        t.ok("only Work and its pins left", moved["folders"] == ["Keep"]
             and not {a, b, c}.intersection(moved["tabs"]) and folder()["saved"] == [["solo", "Keep"]], moved)
        t.ok("the page left behind is in front", state["activeID"] == stay, state)
        sv.cmd({"do": "tospace", "id": solo, "index": 2})
        t.ok("a single pin leaves its folder behind", [f["name"] for f in folder()["folders"]] == ["Keep"])

        def check(label):
            space(action="go", index=2)
            saved = folder()
            groups = saved["folders"]
            t.ok(f"{label}: same folder after First, still folded",
                 [f["name"] for f in groups] == ["First", "Work"]
                 and groups[1]["id"] == work and groups[1]["collapsed"], groups)
            t.ok(f"{label}: Work in order before loose pins, solo outside", saved["saved"] == [
                ["first", "First"], ["alpha", "Work"], ["gamma", "Work"], ["beta", "Work"],
                ["loose", None], ["solo", None],
            ], saved["saved"])

        check("after moving")
        t.ok("the other space kept its page in front", sv.sp("state")["activeID"] == loose)
        sv.quit()
        time.sleep(1)
        sv.launch()
        check("after relaunch")
        space(action="go", index=1)
        left = folder()
        t.ok("relaunch did not bring the pins back", not left["saved"]
             and [f["name"] for f in left["folders"]] == ["Keep"], left)
    finally:
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
