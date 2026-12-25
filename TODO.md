# To do

What is left from the rebrand to Eden, and what has to exist before a
build goes to anyone else. Each item names where it is in the code.

## Before a public release

- [ ] **The first signed builds** Made and signed as `SIGNING.md` says, with
  the certificates and profiles of the team `85L83GK488`: a Mac and an
  iPhone development build, then a notarised `Eden.dmg` (#433).
- [ ] **Passkeys entitlement** Apple gives
  `com.apple.developer.web-browser.public-key-credential` only to an
  organisation's account. Until a profile carries it, passkeys aren't offered
  on the Mac.
- [ ] **The AI engine's App ID** `com.subhajit.eden.ai-engine`, when
  the AI add-on ships (apps/macos/engine.sh signs it).
- [ ] **The iOS default-browser entitlement** Ask Apple for
  `com.apple.developer.web-browser` for `com.subhajit.eden`, so Eden can be
  the default browser on iPhone and iPad. Apple looks only at an app on the
  App Store or on TestFlight with a public link, so a TestFlight build comes
  first. Then add the entitlement to apps/ios/Configuration/Eden.entitlements.
- [x] **A physical iPhone or iPad** on the same Apple Account as the Mac,
  for Handoff (Phase 1): Simulator can't hand off.

## iCloud sync

- [ ] **Deploy the CloudKit schema to production** In CloudKit Console,
  container `iCloud.com.subhajit.eden`: the record type `Item`
  (fields `key`, `v`, `t`, `d`), `ContinuePicture` (`page`, `picture`) and
  the database subscription CKSyncEngine
  keeps (`eden-sync`), made in the development environment by the first
  development builds that synced.
  Until then only development-signed builds sync (TestFlight, the App
  Store and Developer ID builds use production).
- [ ] **Make an Eden profile on another Mac** Profiles other than Personal
  sync by id, so one made separately on each Mac stays apart.

## Updates (off)

- [ ] **A signed feed of Eden's own** Host what `./build.sh release ship`
  makes (`appcast.json`, `appcast.json.zip`, `Eden.zip`, `Eden.dmg`, and
  `intel/` for the Intel build) at `Brand.updateFeed`
  (apps/macos/Sources/Eden/Brand.swift), with `EDEN_DOWNLOAD_URL` pointing at the same
  folder. `./publish.sh <folder>` copies them.
- [ ] **Turn updates on** `Brand.updatesEnabled = true`. That brings back
  Check for Updates… in the Eden menu and the Updates rows in Settings, and
  the AI add-on's engine, which arrives through the same feed.

## Brand

- [ ] **A site** `Brand.website`, the download link in README.md, and
  `Brand.aiCallback` (OpenRouter's sign-in, never loaded) move to Eden's
  own domain.
- [ ] **A feedback mailbox** `Brand.feedbackEmail`: Found something wrong?
  opens a draft with no recipient until there is one.
- [ ] **A screenshot** for README.md.
- [ ] **Homebrew** A cask, once there are releases to point it at.

## Known test failures

- [ ] **Pointer-driven sidebar tests** 4 tests in `PinDragTests` and
  `SidebarPressTests` (apps/macos) fail with 8 assertions. Others in those
  suites fail too if the pointer is used while they run.
