#!/bin/bash
# Runs unit tests by default. For UI tests, serves the pages those
# tests load from this Mac (UITests/Fixtures, over http: WebKit's
# content rules, which the blocker is, don't apply to data: pages). The
# simulator reaches the Mac's localhost; the test is told where through
# TEST_RUNNER_EDEN_FIXTURES, and skips itself without it.
#
#   apps/ios/scripts/test.sh                  on "Eden iPhone 17 Pro"
#   apps/ios/scripts/test.sh "Eden iPad Pro" smoke   core UI paths
#   apps/ios/scripts/test.sh "Eden iPad Pro" full    unit and UI tests
#   apps/ios/scripts/test.sh "Eden iPad Pro" -only-testing:EdenUITests/EdenUITests/testX
#                                             anything after the device goes to xcodebuild
set -euo pipefail
if [[ -z "${EDEN_SERIAL_JOB:-}" ]]; then
    exec "$(dirname "$0")/../../../scripts/serial" "$0" "$@"
fi
cd "$(dirname "$0")/.."
DEVICE="${1:-Eden iPhone 17 Pro}"
shift || true

TEST=(xcodebuild -project Eden.xcodeproj -scheme Eden
      -destination "platform=iOS Simulator,name=$DEVICE" -derivedDataPath .build/xcode
      -parallel-testing-enabled NO test)

case "${1:-}" in
  full) shift ;;
  smoke)
    shift
    set -- -only-testing:EdenUITests/EdenUITests/testBackAndForwardFollowThePages \
           -only-testing:EdenUITests/EdenUITests/testTabsOpenSwitchAndClose \
           -only-testing:EdenUITests/EdenUITests/testThePadShowsItsTabsInTheSidebar "$@"
    ;;
  *)
    selected=false
    only_units=true
    for arg in "$@"; do
      case "$arg" in
        -only-testing:EdenTests|-only-testing:EdenTests/*) selected=true ;;
        -only-testing|-only-testing:*) selected=true; only_units=false ;;
      esac
    done
    if [[ "$selected" == false ]]; then
      set -- -only-testing:EdenTests "$@"
    fi
    if [[ "$only_units" == true ]]; then
      exec "${TEST[@]}" "$@"
    fi
    ;;
esac

PORT="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
LOG="$(mktemp -t eden-fixtures)"
python3 scripts/fixtures.py 127.0.0.1 "$PORT" > "$LOG" 2>&1 &
SERVER=$!
trap 'kill "$SERVER" 2>/dev/null || true' EXIT
# Serving before the tests start, or saying why not.
for _ in $(seq 1 50); do curl -s -o /dev/null "http://127.0.0.1:$PORT/page-one.html" && break; sleep 0.1; done
curl -s -o /dev/null "http://127.0.0.1:$PORT/page-one.html" || { echo "The pages wouldn't serve:" >&2; cat "$LOG" >&2; exit 1; }
TEST_RUNNER_EDEN_FIXTURES="http://localhost:$PORT" "${TEST[@]}" "$@"
