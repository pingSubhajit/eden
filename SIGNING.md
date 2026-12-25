# Signing Eden

Eden is `com.subhajit.eden`, of the team `85L83GK488`, on the Mac, iPhone and
iPad. [Identity.xcconfig](Identity.xcconfig) says so once, and everything else
is named after it:

| | |
|---|---|
| iCloud container | `iCloud.com.subhajit.eden` |
| Handoff activity | `com.subhajit.eden.browsing` |
| Developer tools | `com.subhajit.eden.devtools.lite`, `com.subhajit.eden.devtools.full` |

A Mac with another team's certificate overrides both in
`Identity.local.xcconfig`, which git ignores:

    EDEN_BUNDLE_IDENTIFIER = com.example.eden
    EDEN_TEAM = ABCDE12345

Its Eden is another app to Apple, with its own iCloud container, so it doesn't
sync with the released one. Copy the file into a worktree that has to sign.

## Built in one account, signed in another

Building runs the code being built. Where the signing keys matter, build as a
macOS user that can't reach them, and sign the result as the one who can.
The signer keeps its own copies of `sign.sh`, `Identity.xcconfig`,
`scripts/identity` and the entitlements, and reads them again before taking
a newer one.

### Mac

    EDEN_UNSIGNED=1 EDEN_VERSION=1.0 EDEN_BUILD=7 ./apps/macos/build.sh

makes `apps/macos/build/Eden.app`. Add `EDEN_ARCH=x86_64` for Intel Macs, in
`apps/macos/build/intel/`. Its code, all of it, in the order it is signed:

1. `Contents/PlugIns/DevToolsLite.bundle`, as `com.subhajit.eden.devtools.lite`
2. `Contents/PlugIns/DevToolsFull.bundle`, as `com.subhajit.eden.devtools.full`
3. `Eden.app`, with the app's entitlements. The bundles get none.

Between 2 and 3 the SHA-256 of each bundle's signed executable goes into the
app's `Info.plist`, as `EdenDevToolsLiteSHA256` and `EdenDevToolsFullSHA256`.
Eden refuses tools that don't match, so signing in another order, or with
`--deep`, breaks them. All three need the same certificate and the hardened
runtime.

    ./apps/macos/sign.sh Eden.app "<identity>" <profile>

does all of that. iCloud, push and passkeys go in only when the profile grants
them. A Developer ID profile gets CloudKit's production environment.

The disk image and notarising still belong to `build.sh release ship`, which
builds the code itself: #433.

### iPhone and iPad

    xcodebuild archive -project apps/ios/Eden.xcodeproj -scheme Eden \
      -configuration Release -destination 'generic/platform=iOS' \
      -archivePath Eden.xcarchive CODE_SIGNING_ALLOWED=NO \
      MARKETING_VERSION=1.0 CURRENT_PROJECT_VERSION=7

makes `Eden.xcarchive/Products/Applications/Eden.app`. It is one executable,
with no frameworks, extensions or other nested code. Before signing, check that
`CFBundleIdentifier` and `EdenBundleIdentifier` in its `Info.plist` are the
bundle id, and `EdenTeam` the team. Unsigned, it carries no
entitlements. The signed app needs these:

| Entitlement | Development | App Store |
|---|---|---|
| `application-identifier` | `85L83GK488.com.subhajit.eden` | the same |
| `com.apple.developer.team-identifier` | `85L83GK488` | the same |
| `com.apple.developer.icloud-container-identifiers` | `iCloud.com.subhajit.eden` | the same |
| `com.apple.developer.icloud-services` | `CloudKit` | the same |
| `com.apple.developer.icloud-container-environment` | `Development` | `Production` |
| `aps-environment` | `development` | `production` |
| `get-task-allow` | true | false |
| `beta-reports-active` | absent | true |

The profile goes in as `embedded.mobileprovision`.

## The first launch under a new id

macOS keeps an app's settings, its cookies and sites' data under its bundle
id. A Mac coming from `com.subhajit.eden.beta` has them copied at first launch
(`Carried.swift`). Some things belong to the id or the team, and start over:

- A proxy's password and AI keys have to be entered again, and sites that keep
  only a session cookie ask you to sign in.
- Saved passwords stay, but macOS asks for the login password the first time
  each is used.
- The default browser, and the camera, microphone, location, contacts and
  notification permissions, are asked for again.
- Layout backups in iCloud have to be turned on again.

`install.sh` won't put one id over another without `EDEN_NEW_ID=1`. Both use
the same tabs and history, each with its own iCloud container, so going back
and forth can bring back what was deleted in between.

On an iPhone or iPad the new app is installed beside the old one, and gets
everything that syncs from iCloud once a Mac has sent it there.
