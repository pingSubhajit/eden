#!/usr/bin/env python3
"""The first window registers before the menus watch it (#117). A new window
comes to the front (#1146), with the address field up and no tab made.

Build first (`./build.sh`), then `python3 Tests/new_window_front.py`.
"""
import json
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("new-window-front")
t = sv.T()
try:
    sv.setup()
    start = time.strftime("%Y-%m-%d %H:%M:%S%z")
    sv.launch()
    first = sv.cmd({"do": "windows"})["windows"]
    t.ok("the scene is the only window and is in front",
         len(first) == 1 and first[0]["scene"] and first[0]["front"], first)
    # Check only this launch, before opening a page or another window. A
    # previous run can have had the same PID.
    if len(sv.started) != 1:
        t.ok("found the PID of the probe just launched", False, sv.started)
    else:
        pid = next(iter(sv.started))
        predicate = (f'process == "Eden" AND processID == {pid} AND subsystem == "com.apple.runtime-issues" '
                     'AND category == "SwiftUI" AND eventMessage BEGINSWITH "Publishing changes from within view updates"')
        faults = json.loads(subprocess.check_output(
            ["/usr/bin/log", "show", "--start", start, "--style", "json", "--predicate", predicate]))
        t.ok("no SwiftUI publication fault at launch", not faults, [f["timestamp"] for f in faults])
    sv.page("a")
    st = sv.cmd({"do": "windows", "action": "new"})
    ws = st["windows"]
    t.ok("two windows", len(ws) == 2, ws)
    t.ok("the new one is in front, with no click", len(ws) == 2 and ws[1]["front"] and not ws[0]["front"], [(w["n"], w["front"]) for w in ws])
    # ⌘N: the address field up over nothing in front, and no tab made for it.
    front = sv.cmd({"do": "launcher", "action": "state"})
    t.ok("⌘N raises the address field", front.get("editing") is True, front)
    t.ok("…with no tab made", front.get("tabs") == [] and front.get("active") == "", front)
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
