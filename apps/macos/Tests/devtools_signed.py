#!/usr/bin/env python3
"""Exercise the shipped packages in a signed Mac build, in a throwaway world."""

import time

import split_view as sv


def check_inspector_keys():
    def expect(full=False, native=False):
        deadline = time.monotonic() + 5
        while True:
            state = sv.cmd({"do": "inspectorState"})
            if state["full"] == full and state["native"] == native:
                return state
            if time.monotonic() >= deadline:
                raise AssertionError((full, native, state))
            time.sleep(0.1)

    def check_name(title):
        menu = sv.cmd({"do": "menus"})["menus"]["View"]
        assert "Web Inspector" in menu, menu
        assert ("Developer Tools" in menu) == (title == "Developer Tools"), menu
        offers = sv.cmd({"do": "field", "text": "devtools"})["offers"]
        sv.cmd({"do": "suggest", "action": "esc"})
        assert title in offers, offers

    f12 = {"do": "press", "code": 111, "chars": "\uf70f"}
    shortcut = {"do": "press", "code": 34, "chars": "i", "mods": ["cmd", "opt"]}
    # Update the hidden window's menu before using its keyboard equivalent.
    # Reading the menu and command names must leave the package unloaded.
    check_name("Developer Tools")
    assert not expect()["loaded"]
    sv.cmd(f12)
    expect(full=True)
    sv.cmd(shortcut)
    expect()
    # A loaded Full package must not take F12 after changing inspectors.
    sv.cmd({"do": "inspectorState", "useFull": False})
    check_name("Web Inspector")
    sv.cmd(f12)
    expect(native=True)
    sv.cmd(shortcut)
    expect()
    sv.cmd({"do": "inspectorState", "useFull": True})


def main():
    sv.use("devtools-signed")
    sv.setup(**sv.IN_ORDER)
    try:
        sv.launch()
        sv.page("tall")
        check_inspector_keys()
        common = ["lighthouse", "recorder", "device"]
        for edition in ("full", "lite"):
            result = sv.cmd({"do": "toolPackages", "edition": edition, "useDefault": edition == "full"})
            items = common if edition == "lite" else ["devtools", "console", "pick"] + common
            assert result["items"] == items, result
            assert result["open"] and result["closed"] and result["removed"], result
            print(edition, "opened and removed")
    finally:
        sv.finish()


if __name__ == "__main__":
    main()
