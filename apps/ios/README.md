# Eden for iPhone and iPad

The iOS and iPadOS browser, built on the code it shares with the Mac app
(`packages/EdenCore`):

- **Tabs and one field** for addresses and searches, with suggestions from
  your search engine, open tabs, pins and history. On iPhone three pieces of
  glass float at the bottom: Back, a pill that names the site, and Tabs. A
  tap on the pill types over the address, the page staying in sight under
  the suggestions; holding it opens the page menu:
  the address with Back, Forward, Copy Link and Reload, tiles for Share,
  Pin, Find and Reading, the page's tools, then History, Settings and Close
  Tab. Tabs opens a deck of cards like the iPhone's app switcher that the
  page zooms in and out of, a room for each space and one for private,
  with the space's pins and their folders in tiles at its foot.
  Swiping sideways on the bar walks to the next tab or the one before,
  and swiping up brings up the tabs. Reading on down a page folds the bar
  to the site's name, following the page. The page runs up under the
  status bar, with the colour at its top carried up behind the clock, and
  softens under the bar toward the screen's edge.
  On iPad the window is the Mac's: a column down the side in the space's
  colours, with the address at its head, then the space's squares, its other
  devices, its pinned rows and folders, and under the line its open tabs and
  groups, and the page a card beside it. A drag reorders, pins, files and
  groups, a swipe across the column changes space, a hold shows the page and
  the tab's menu, and the column's edge pulls it wider. Typing is on one
  piece of glass over the page, out of the address or, for a new tab, over
  the middle of the page. ⌘S or the button at the column's head puts it
  away: the page takes the whole window, and a bar at its foot folds to the
  site's name as the iPhone's does. The bar's first button brings the column
  back over the page, until a page is chosen or the one behind is tapped,
  and the button at its head then keeps it open beside the page. The bar and
  the column are one piece of glass (ColumnMorph), which slides to the side
  and grows, and comes back the same way.
- **Split View** on iPad shows two or three pages at once (Splits, laid out
  by EdenCore's TabSplit as on the Mac), each a card with a handle for its
  menu. The keyboard, the address and the page's menu go by the page last
  touched. A split is one row in the column and one place among the pins,
  and is saved with the tabs. Without room for all its pages, 320 points
  wide and 240 tall each, the window shows only the page in front. The
  layout of a pinned split stays on the device, while its pins sync.
- **Private tabs**, with a store of their own that keeps nothing, no history,
  and a dark bar so it's plain which kind is in front.
- **The Mac's blocker** (Shield and its YouTube rules), on unless turned off.
- **Pins** are where pages are kept, as on the Mac: squares, rows, and
  folders of rows, in the iPad's column, in tiles at the foot of the iPhone's
  tabs, and on a new tab's start page, beside the sites you visit most.
  Bookmarks from before are brought in once as pinned rows, those at the top
  in a folder named Bookmarks and each folder's in a folder of its name.
  Saved Pages keeps them available until the first sync shows which ones are
  already pins.
- **History**, kept on the device, searchable, and can be cleared.
- **Search suggestions** start on. With iCloud sync on, your choice of
  engine and the suggestions switch follow you across devices. Each device
  asks the engine for suggestions as you type outside private tabs.
- **Handoff** starts off on iPhone and iPad and on for Mac. You can still
  receive pages when offering is off. Private tabs are never offered.

The ordinary tabs come back at the next launch (`tabs.json`); private ones
never do. Everything is kept in the app's own folder (EdenCore's Store).

| | |
|---|---|
| Bundle id | `com.subhajit.eden`, the same as the Mac app |
| Team | `85L83GK488`, the same as the Mac app (`Identity.xcconfig`) |
| Signing | Automatic, or unsigned for another account to sign (`SIGNING.md`) |
| iOS | 27.0 or later, iPhone and iPad |
| iCloud | CloudKit, container `iCloud.com.subhajit.eden` |
| Shared code | `packages/EdenCore`, linked as a local package |
| Handoff | Takes `NSUserActivityTypeBrowsingWeb` and `com.subhajit.eden.browsing`; offers the page it shows as the second |

## Building

The Xcode project is generated, never edited by hand, so it stays readable
in review. After adding or removing a source file:

    python3 apps/ios/scripts/generate-project.py

For the simulator, with no account needed:

    xcodebuild -project apps/ios/Eden.xcodeproj -scheme Eden \
      -destination 'generic/platform=iOS Simulator' -derivedDataPath apps/ios/.build/xcode build

For a device, signed with the team; `-allowProvisioningUpdates` lets Xcode
make or refresh the development profile:

    xcodebuild -project apps/ios/Eden.xcodeproj -scheme Eden \
      -destination 'generic/platform=iOS' -derivedDataPath apps/ios/.build/xcode \
      -allowProvisioningUpdates build

The unit tests (Swift Testing, in `Tests/`) and the UI tests (XCTest, in
`UITests/`, driving the app as a person would) run on a simulator:

    apps/ios/scripts/test.sh                      # "Eden iPhone 17 Pro"
    apps/ios/scripts/test.sh "Eden iPad Pro 13" smoke  # sidebar and navigation
    apps/ios/scripts/test.sh "Eden iPhone 17 Pro" full  # both suites
    apps/ios/scripts/test.sh "Eden iPad Pro 13" -only-testing:EdenUITests/EdenUITests/testX

The device comes first. With no selection the script runs unit tests.
Use `smoke` for basic navigation and tabs, `full` for both suites or
`-only-testing` for specific tests. Other options go to `xcodebuild`.

The script serves `UITests/Fixtures` from this Mac, over http (the
blocker, WebKit's content rules, doesn't apply to a `data:` page), and the
UI tests load those pages and wait for their own words before going on: the
address field says where a tab is going before the page has arrived. The unit tests run in a test world of
their own (`EDEN_PROBE` in the scheme), and each UI test starts the app in
another with nothing in it (`EDEN_FRESH`), with a website store of its own
cleared before any page loads, so nothing of anyone's browsing is read or
written.

The UI tests also run on a real iPhone or iPad joined by cable, unlocked,
with the pages served on this Mac's local network address; Eden asks once
to reach it, and the tests allow it. Signing the test runner takes an
Xcode account, or an App Store Connect API key in `EDEN_ASC_KEY`,
`EDEN_ASC_KEY_ID` and `EDEN_ASC_ISSUER`:

    apps/ios/scripts/test-device.sh <udid> -only-testing:EdenUITests/EdenUITests/testX

On iPad, each UI step waits up to a minute for the app to look idle once a
page is showing: XCTest finds something still animating there, though Eden
itself sits at no CPU (measured). The run takes about 13 minutes instead of
3; the results are the same.

The team and bundle id are in `Identity.xcconfig` at the repository's root. An
`Identity.local.xcconfig` beside it (git-ignored) overrides them on one Mac.

## Checking Handoff by hand

Handoff needs two real devices: Simulator can't hand off. Both signed in to
the same Apple Account, with Bluetooth and Wi-Fi on and Handoff on (System
Settings › General › AirDrop & Handoff on the Mac; Settings › General ›
AirPlay & Continuity on the iPhone). Both apps signed by the team: the
iPhone's development build, and a Mac build signed with the team's
certificate rather than ad-hoc (`EDEN_SIGN_IDENTITY` in apps/macos/build.sh).

1. Check that Handoff is on in Eden’s General settings on both devices.
   Open a page on the Mac.
2. On the iPhone, open the app switcher: Eden's banner at the bottom offers
   the page. Tap it, and Eden opens on it.
3. Back on the Mac, Eden's icon at the left of the Dock (or in ⌘Tab) offers
   the page the iPhone shows. Click it, and it opens in a tab.

A private tab in front offers nothing, and nor does a page that isn't on
the web. The probe test `apps/macos/Tests/handoff.py` checks the Mac's half
without devices.

## The icon

The icon is `brand/AppIcon.icon` at the top of the repository, an Icon
Composer document the Mac app builds from too. Open it in Icon Composer to
change it; the project points at it where it is.
