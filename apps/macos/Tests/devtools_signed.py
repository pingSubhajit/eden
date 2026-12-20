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
        for edition in ("lite", "full"):
            result = sv.cmd({"do": "toolPackages", "edition": edition})
            items = common if edition == "lite" else ["devtools", "console", "pick"] + common
            assert result["items"] == items, result
            assert result["open"] and result["closed"] and result["removed"], result
            print(edition, "installed, opened and removed")
    finally:
        sv.finish()


if __name__ == "__main__":
    main()
