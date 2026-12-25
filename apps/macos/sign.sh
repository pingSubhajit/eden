#!/bin/bash
# Signs an assembled Eden.app: the developer tools first, then the app.
#
#   ./sign.sh APP IDENTITY [PROFILE]
#
# build.sh calls it. It is a script of its own so that a build can be made in
# one macOS account and signed in another, which has the keys and never runs
# code being built (SIGNING.md).
#
# What the app may do comes from PROFILE: iCloud and passkeys go in when the
# profile grants them. A restricted entitlement with no profile behind it is
# an app that won't open.
set -euo pipefail
APP="${1:?usage: sign.sh APP IDENTITY [PROFILE]}"
IDENTITY="${2:?usage: sign.sh APP IDENTITY [PROFILE]}"
PROFILE="${3:-}"
HERE="$(cd "$(dirname "$0")" && pwd)"
BUNDLE_ID="$("$HERE/../../scripts/identity" bundle)"
TEAM="$("$HERE/../../scripts/identity" team)"
INFO="$APP/Contents/Info.plist"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Both what macOS goes by and what Eden does (Identity.swift).
for WANT in "CFBundleIdentifier $BUNDLE_ID" "EdenBundleIdentifier $BUNDLE_ID" "EdenTeam $TEAM"; do
  [ "$(plutil -extract "${WANT% *}" raw -o - "$INFO")" = "${WANT#* }" ] \
    || { echo "$APP wasn't built as $BUNDLE_ID of $TEAM: ${WANT% *}" >&2; exit 1; }
done

cp "$HERE/Eden.entitlements" "$WORK/entitlements"
rm -f "$APP/Contents/embedded.provisionprofile"
if [ -n "$PROFILE" ]; then
  security cms -D -i "$PROFILE" > "$WORK/profile" 2>/dev/null
  # By hash, whether the identity was given as one or by name.
  SIGNER="$(security find-identity -v -p codesigning | grep -F -e " $IDENTITY " -e "\"$IDENTITY\"" | awk '{ print $2 }' || true)"
  python3 -I - "$WORK" "$BUNDLE_ID" "$TEAM" "$SIGNER" <<'PY'
import hashlib, plistlib, sys
work, bundle, team, signer = sys.argv[1:]
with open(f"{work}/profile", "rb") as file: profile = plistlib.load(file)
with open(f"{work}/entitlements", "rb") as file: wanted = plistlib.load(file)
grants = profile["Entitlements"]
name = "com.apple.application-identifier"
if grants.get(name) != f"{team}.{bundle}":
    sys.exit(f"the profile is for {grants.get(name)}, and this build is {team}.{bundle} (Identity.xcconfig)")
# Signed by any other, the app would verify and then not open.
if not {hashlib.sha1(cert).hexdigest().upper() for cert in profile["DeveloperCertificates"]} & set(signer.split()):
    sys.exit("the profile doesn't name the certificate this would be signed with")
# The two that tie the app to the profile.
wanted[name] = grants[name]
wanted["com.apple.developer.team-identifier"] = team
container = f"iCloud.{bundle}"
if container in grants.get("com.apple.developer.icloud-container-identifiers", []):
    wanted["com.apple.developer.icloud-container-identifiers"] = [container]
    wanted["com.apple.developer.icloud-services"] = ["CloudKit"]
    # The silent push that says another device changed something.
    push = "com.apple.developer.aps-environment"
    if push not in grants:
        sys.exit("the profile has iCloud but not push notifications, which sync needs")
    wanted[push] = grants[push]
    # A Developer ID profile is for every Mac, and for what is released.
    if profile.get("ProvisionsAllDevices"):
        wanted["com.apple.developer.icloud-container-environment"] = "Production"
    print("icloud: granted by the profile")
else:
    print("icloud: not in the profile, so this build can't sync")
# Apple grants this to browsers on request, for any site's passkeys.
passkeys = "com.apple.developer.web-browser.public-key-credential"
if grants.get(passkeys) is True:
    wanted[passkeys] = True
    print("passkeys: granted by the profile")
with open(f"{work}/entitlements", "wb") as file: plistlib.dump(wanted, file)
PY
  cp "$PROFILE" "$APP/Contents/embedded.provisionprofile"
fi

# Only the two bundles made by build.sh can load, so nothing else is signed.
# They go before the app, whose signed plist pins each executable. The app's
# entitlements are never passed on.
for PRODUCT in DevToolsLite DevToolsFull; do
  BUNDLE="$APP/Contents/PlugIns/$PRODUCT.bundle"
  IDENT="$BUNDLE_ID.devtools.$(printf '%s' "${PRODUCT#DevTools}" | tr 'A-Z' 'a-z')"
  codesign --force --timestamp --options runtime --identifier "$IDENT" --sign "$IDENTITY" "$BUNDLE"
  codesign --verify --strict --all-architectures \
    -R="anchor apple generic and identifier \"$IDENT\" and certificate leaf[subject.OU] = \"$TEAM\"" "$BUNDLE"
  HASH="$(shasum -a 256 "$BUNDLE/Contents/MacOS/$PRODUCT")"
  plutil -replace "Eden${PRODUCT}SHA256" -string "${HASH%% *}" "$INFO"
done
codesign --force --timestamp --options runtime \
  --entitlements "$WORK/entitlements" --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict --all-architectures \
  -R="anchor apple generic and identifier \"$BUNDLE_ID\" and certificate leaf[subject.OU] = \"$TEAM\"" "$APP"
echo "signed as: $IDENTITY"
