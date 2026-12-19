# Roadmap

What is being built, what comes next, and what is not planned. What has
shipped is in [CHANGELOG.md](CHANGELOG.md); what is left from the rebrand
is in [TODO.md](TODO.md).

## Being built

- **Rebrand to Eden** Renamed and signed. Done in
  0.1.0; the open ends are in TODO.md.

## Next: Eden on iPhone and iPad

A companion app for iOS and iPadOS, and the tabs moving between it and
the Mac.

1. **Handoff from the Mac** *Built. On by default on Mac, off on iPhone
   and iPad.* The page in
   front is offered to your other devices (`NSUserActivity`), and a page
   handed off from them opens in Eden. Eden for iPhone and iPad takes it,
   and offers the page it shows back.
2. **A shared core** *Built.* `packages/EdenCore`, a Swift package both
   apps build: where things are kept, the address field's sense of what
   was typed, history, the blocker's rules, the data that syncs and its
   merge, and the Handoff rules; since, spaces and pins (their files and
   rules), hidden elements and reading mode.
3. **Eden for iOS and iPadOS** *Built.* Tabs and one field (at the bottom
   on iPhone, with a sidebar of tabs on iPad), private tabs, the blocker,
   bookmarks and history, on the shared core, with the same bundle id as the
   Mac (`com.subhajit.eden.beta`). Since, from the Mac: reading mode, hidden
   elements, and spaces and pins.
4. **Your tabs on every device** *Built, on unless turned off.* Open tabs
   from your other devices, bookmarks, history, spaces, pins and settings,
   through your private CloudKit database, on Apple's CKSyncEngine
   (CloudSync and CloudKitTransport in EdenCore) under the existing merge
   (SyncMerge.swift). Development builds only until the
   schema is deployed to production (TODO.md). Spaces and pins sync from
   iPhone and iPad too, taken over from the Mac without a change on upgrade.

## Not planned

- **Windows and Linux** Eden is made of the Mac's own WebKit and AppKit.
- **macOS before 14** The app leans on what macOS 14 added to WebKit.
