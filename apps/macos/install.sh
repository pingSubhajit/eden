#!/bin/bash
# Puts build/Eden.app in /Applications in place of the Eden there.
#
#   ./build.sh > /tmp/eden-build.log && ./install.sh
#   ./install.sh FOLDER      into another folder, to try this script out
#   EDEN_NEW_ID=1 ./install.sh
#                            over an Eden with another bundle id
#
# The old app is swapped out whole, never copied over: ditto merges into a
# bundle that is already there, so a file the new build dropped would stay
# and break the signature (#430). The copy is made and checked before Eden is
# asked to quit, so a bad build changes nothing, and if a step after that
# fails the old app goes back. Only the app is replaced: nothing in
# ~/Library is touched.
set -euo pipefail
# The same queue as builds, so none replaces build/Eden.app mid-copy.
if [[ -z "${EDEN_SERIAL_JOB:-}" ]]; then
  exec "$(dirname "$0")/../../scripts/serial" "$0" "$@"
fi

FOLDER="$(cd "${1:-/Applications}" && pwd -P)"
cd "$(dirname "$0")"
APP="$FOLDER/Eden.app"
TEAM="$(../../scripts/identity team)"

# By the path it runs from: a test Eden running from a build folder has the
# same bundle id, and is left alone.
running() {
  ps -axo pid=,comm= | awk -v path="$APP/Contents/MacOS/Eden" \
    '{ pid = $1; sub(/^ *[0-9]+ +/, ""); if ($0 == path) print pid }'
}

# On the same volume as the app, so that both moves are renames.
STAGE="$(mktemp -d "$FOLDER/.eden-install.XXXXXX")"
REOPEN=""
finish() {
  if [ -d "$STAGE/old/Eden.app" ] && [ ! -e "$APP" ]; then
    mv "$STAGE/old/Eden.app" "$FOLDER/" \
      || { echo "the old Eden is in $STAGE/old: move it back to $FOLDER" >&2; exit 1; }
  fi
  rm -rf "$STAGE"
  if [ -n "$REOPEN" ]; then open "$APP"; fi
}
trap finish EXIT
trap 'exit 1' HUP INT TERM
mkdir "$STAGE/new" "$STAGE/old"

ditto build/Eden.app "$STAGE/new/Eden.app"
# ditto can run out of disk and still say it succeeded.
diff -rq build/Eden.app "$STAGE/new/Eden.app" >&2 \
  || { echo "the copy doesn't match build/Eden.app: not installed" >&2; exit 1; }
# Signed by the team as well as intact: an ad hoc build loses iCloud and
# the passwords.
codesign --verify --deep --strict \
  -R="anchor apple generic and certificate leaf[subject.OU] = \"$TEAM\"" "$STAGE/new/Eden.app" \
  || { echo "build/Eden.app isn't a whole build signed by the team: not installed" >&2; exit 1; }

# Another bundle id is another iCloud container and other sign-ins, over the
# same tabs and history: changed by hand, never by a routine build.
if [ -e "$APP" ] && [ -z "${EDEN_NEW_ID:-}" ]; then
  OLD="$(plutil -extract CFBundleIdentifier raw -o - "$APP/Contents/Info.plist")"
  NEW="$(plutil -extract CFBundleIdentifier raw -o - "$STAGE/new/Eden.app/Contents/Info.plist")"
  [ "$OLD" = "$NEW" ] \
    || { echo "$APP is $OLD and this build is $NEW: not installed (EDEN_NEW_ID=1 to change over)" >&2; exit 1; }
fi

# Quit as ⌘Q does, which saves the session. Never killed: if it won't go,
# nothing is replaced.
for PID in $(running); do
  REOPEN=1
  osascript -l JavaScript -e "ObjC.import('AppKit');
    \$.NSRunningApplication.runningApplicationWithProcessIdentifier($PID).terminate" > /dev/null
done
for _ in {1..60}; do
  [ -z "$(running)" ] && break
  sleep 0.5
done
[ -z "$(running)" ] || { echo "Eden didn't quit in 30 seconds: not installed" >&2; exit 1; }

# Into the folder rather than onto the app's own path: mv would put one app
# inside another if something were already there, and this way it refuses.
if [ -e "$APP" ]; then mv "$APP" "$STAGE/old/"; fi
mv "$STAGE/new/Eden.app" "$FOLDER/"
echo "installed: $APP"
