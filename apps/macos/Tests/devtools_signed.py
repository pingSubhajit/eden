#!/usr/bin/env python3
"""Exercise the shipped packages in a signed Mac build, in a throwaway world."""

import split_view as sv


def main():
    sv.use("devtools-signed")
    sv.setup(**sv.IN_ORDER)
    try:
        sv.launch()
        sv.page("tall")
        common = ["lighthouse", "recorder", "device"]
        # The first inspector shortcut must work without visiting Settings.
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
