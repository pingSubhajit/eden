#!/usr/bin/env python3
"""Check ⌘Z through the window and web view in a signed Mac build.

Run python3 Tests/split_undo.py after building. A hidden window has no
key window for posted shortcuts, so keyeq runs Eden's hook and gives the
page a chance to handle the key, just as AppKit would.
"""
import subprocess
import time

import split_view as sv


def z_key():
    """The key code that types z on this Mac's keyboard layout. Eden reads
    a shortcut by what its key types (6 on QWERTY, 13 on AZERTY)."""
    js = ('ObjC.import("AppKit"); var c = -1; for (var k = 0; k < 51 && c < 0; k++) {'
          ' var e = $.NSEvent.keyEventWithTypeLocationModifierFlagsTimestampWindowNumberContextCharactersCharactersIgnoringModifiersIsARepeatKeyCode('
          '$.NSEventTypeKeyDown, $.NSMakePoint(0, 0), 0, 0, 0, $(), "x", "x", false, k);'
          ' if (ObjC.unwrap(e.charactersByApplyingModifiers(0)) === "z") c = k; } c')
    out = subprocess.run(["osascript", "-l", "JavaScript", "-e", js], capture_output=True, text=True).stdout.strip()
    return int(out) if out.lstrip("-").isdigit() and int(out) >= 0 else 6


Z = z_key()


def undo():
    # Wait until the incoming page has a window to receive the key.
    time.sleep(0.8)
    sv.cmd({"do": "keyeq", "code": Z, "chars": "z"})
    return sv.sp("state")


def main():
    sv.use("split-undo")
    sv.setup(splitView=True, **sv.IN_ORDER)
    try:
        sv.launch()
        a, b, c = [sv.page(name) for name in ("a", "b", "c")]
        first = sv.sp("state")
        pair = {"id": b, "with": a, "side": "right"}
        assert sv.sp("pair", **pair)["splits"][0]["tabs"] == [a, b]
        result = undo()
        assert not result["splits"], result["splits"]
        assert sv.order(first) == sv.order(result)
        assert first["activeID"] == result["activeID"]

        before = sv.sp("pair", **pair)["splits"]
        resized = sv.sp("fraction", split=before[0]["id"], fraction=0.35)
        assert resized["splits"][0]["sizes"] != before[0]["sizes"]
        assert undo()["splits"] == before

        third = {"id": c, "with": b, "side": "bottom"}
        assert sv.sp("pair", **third)["splits"][0]["tabs"] == [a, b, c]
        assert undo()["splits"] == before

        # A page that handles its own undo must keep the new split.
        sv.ev(c, """document.addEventListener("keydown", e => {
            if (e.metaKey && e.key === "z") {
                e.preventDefault()
                window.tookKey = true
            }
        }); true""")
        added = sv.sp("pair", **third)["splits"]
        assert undo()["splits"] == added
        assert sv.ev(c, "!!window.tookKey")
        print("Split creation, resizing, adding a pane and page undo passed")
    finally:
        sv.finish()


if __name__ == "__main__":
    main()
