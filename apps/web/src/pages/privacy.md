---
layout: ../components/Legal.astro
title: Privacy Policy
description: What Eden and this website do with your information. Eden has no account, no server and no telemetry, and your tabs sync through your own iCloud.
summary: What Eden does with your information on your Mac, iPhone and iPad, and what this website does. Eden has no account, no server of its own and no telemetry, so your browsing never reaches us.
effective: 2026-12-20
---

## The short version

- Eden sends us nothing. There’s no Eden account, no Eden server, and no analytics, advertising or crash reporting in the apps or on this website.
- The sites you visit and the search engine you choose see what any browser shows them. Eden blocks ads and trackers by default.
- With sync on, your tabs, history and settings travel between your devices through your own iCloud. We can’t read them.
- Private tabs stay on the device where you open them, and Eden forgets their site data when you close them.

## Who we are

Eden and this website are made by Subhajit Kundu. In this policy, “we” and “us” mean Subhajit Kundu.

Because Eden doesn’t send us anything, we don’t hold personal information about the people who use it. The only way information about you reaches us is if you contact us on GitHub, as described [below](#questions).

## What reaches us

Nothing from the apps. Eden has no account to create and doesn’t report what you do, how often you open it or what goes wrong. It contains no analytics, advertising or crash-reporting code from anyone else, and it doesn’t use an advertising identifier.

Eden’s source code is public, so you can [check this for yourself](https://github.com/pingSubhajit/eden).

## The sites you visit

When you open a page, Eden asks the site for it, as any browser does. The site receives your IP address, the page you asked for, details of your browser and device, and the cookies it has set before. What the site does with that is covered by its own privacy policy.

To show a site properly, Eden may also ask that site for:

- **its icon,** fetched from the site itself rather than from an icon service;
- **its search description,** on the Mac, when you visit a site’s home page in an ordinary tab, so you can search that site from the address field;
- **a preview,** on iPhone and iPad, when you look at a tab open on your other device and no synced preview exists. Eden loads that public page in a separate view with no cookies, stored data or scripts, just to take a picture of it.

Eden also limits what sites can learn:

- **Ads and trackers are blocked** by default. The blocking rules are built into the app, so nothing is downloaded to keep them up to date.
- **On the Mac,** where macOS supports it, Eden tells sites not to sell or share your data, using the Global Privacy Control signal, and removes tracking codes that some links add to their addresses. Both start on, and private tabs always use them.
- **Cross-site tracking prevention** is on by default on the Mac.

## Searching

A search you type in the address field goes to the search engine set in Settings. You can choose a different engine there, or enter your own.

**Search suggestions** are on by default on Mac, iPhone and iPad. Each device sends search words directly to your chosen engine while you type, before you submit a search. Eden skips private tabs and custom engines. It filters out text that looks like an address, a file path, an email address or a secret, and sends no cookies with these requests.

Turn suggestions off in Settings › Browsing to keep finding tabs, pins and history without asking the engine. With iCloud sync on, that choice applies across your devices. Eden keeps unfinished queries and the lists of suggestions out of iCloud.

## Sync through your iCloud

Sync is on by default. It uses a private database in your own iCloud account, which Apple runs under its own privacy policy. Eden has no server in between, and we can’t read what’s there.

With sync on, these travel between your devices:

- **Open tabs** on each device: their addresses, titles, spaces, groups, how far down each page you’ve scrolled and whether it’s in Reading Mode. The device’s name and when it was last used go with them, along with pages closed in the last ten minutes.
- **Small pictures** of the page in front and of the pages closed in the last ten minutes, so your other devices can show them. On iPhone and iPad, you can turn this off with Sync tab previews.
- **History:** up to 2,000 places, with each page’s address, title, number of visits and the time of the last visit.
- **Spaces, pins, folders and bookmarks.**
- **Settings,** including your search engine and whether it offers suggestions.
- **Requests to open or close a tab on another device.** Each one is deleted once that device has acted on it, or after three days.

These never sync: passwords, cookies and site data, private tabs, extensions and downloads. Each device is identified to the others by a random code.

Turning sync off stops Eden from syncing, but it doesn’t remove what’s already in iCloud. To remove that too, delete Eden’s data from iCloud storage in your device’s settings.

**Layout backups,** on the Mac, start off. Turn them on and Eden keeps up to 14 daily copies of your spaces, pins, groups and the addresses and titles of your tabs in your iCloud. They don’t include history, cookies or passwords.

## Handoff

With Handoff on, Eden offers the page in front to your nearby devices through Apple. The page’s address and title go with it, along with your place on the page, whether it’s in Reading Mode, its space and the device’s name. Private tabs are never offered, and pages aren’t added to search on your device or anywhere else.

Eden enables Handoff by default on Mac and leaves it off on iPhone and iPad. You can change it separately on each device in Settings › General.

## What stays on your device

Everything else Eden keeps stays on the device it was made on:

- **Tabs, history, spaces and settings,** in Eden’s own folder on the device.
- **Passwords** you save on the Mac, in the macOS keychain, for that Mac only.
- **Cookies and site data,** with a separate store for each space that keeps its own sign-ins. Session cookies that Eden keeps across a restart are sealed with a key that never leaves the device.
- **Downloads,** in the Downloads folder on the Mac, and in Eden’s Downloads folder in Files on iPhone and iPad. Downloads from private tabs work differently, as described below.

Eden’s diagnostic messages go to your device’s system log, and the names of the sites you visit are hidden in them.

## Private tabs

A private tab has its own storage for cookies and site data, kept in memory. When you close it, Eden lets go of that data.

Pages you open in a private tab aren’t added to history, aren’t synced, aren’t offered through Handoff and never send search suggestions. On iPhone and iPad, you can also have Eden close private tabs, or lock them with Face ID, when you leave the app. Both start off.

A private tab doesn’t hide your visit from the site, your network or your search engine.

On the Mac, a file you download from a private tab is an ordinary file that stays in your Downloads folder. On iPhone and iPad, it’s kept apart from your other downloads and deleted when you close the private tab, so save anything you need before you close it.

## Features that send more

These features share more than the sites you visit. Each one starts off, and you choose whether to use it.

- **Proxy,** on the Mac. What Eden fetches goes through the proxy you set, which can see it. Addresses on the Mac itself and local network names stay direct. A video or voice call can send its traffic outside the proxy, which can show sites your real address. The proxy’s password stays in the keychain on that Mac.
- **Extensions,** on the Mac. When you install an extension, Eden sends the store you install it from the extension’s ID and version and your operating system. It then checks for updates about once a day. An extension can read and change the pages you let it, and may send information to its own developer under that developer’s policy.
- **Your own filter lists.** Eden downloads each list from the address you give it and refreshes it about once a day.
- **Markdown in Reading Mode.** Eden asks the site for a Markdown copy of the page, if it offers one.
- **Apple Passwords,** on the Mac. Eden can offer the passwords you keep in Apple Passwords. It doesn’t keep a copy of them.
- **Your contact card,** on the Mac. Eden can read your own card in Contacts to fill in forms. It doesn’t keep a copy.
- **Camera, microphone, location and notifications.** A site can only use them after you allow it. On the Mac, a private tab can’t show notifications.
- **Scripting,** on the Mac. Apps you allow can read the addresses and titles of your ordinary tabs, never your private ones.

**Translate Page** works on your device. macOS may download language files from Apple the first time you translate.

## This website

This website doesn’t set cookies, run analytics or track you. Its fonts come from this website too.

Like any website, the service that hosts it receives the information your browser sends with each request, such as your IP address, the page you asked for and details of your browser.

When you open the changelog, your browser asks GitHub for the latest changes. GitHub receives your IP address. The request leaves out cookies and the address of the page you came from.

The preview on the homepage runs in your browser and sends us nothing. If you type a web address into its address field, that site loads inside the preview, in a sandbox and without being told which page sent you, and it receives your request like any other visit. A search in the preview stays in your browser unless you choose to search the web, which opens your search engine in a new window.

## Children

Eden doesn’t collect information from anyone, including children.

## Your choices

Because we don’t hold your information, there’s nothing for us to look up, correct or delete. You stay in control of it on your devices:

- Turn search suggestions, sync, tab previews, Handoff and the other features above on or off in Settings.
- Clear your history, and clear cookies and site data, in Settings.
- Delete Eden’s data from iCloud in your device’s iCloud storage settings.
- Delete Eden. On iPhone and iPad, that removes its data from the device. On the Mac, clear your browsing data first, then delete the app and Eden’s folder at `~/Library/Application Support/Eden`. Passwords you saved stay in the keychain until you remove them.

## Changes

If Eden starts to handle information differently, we’ll update this policy before that version is released, and change the date at the top of this page. Every earlier version stays public in the [repository’s history](https://github.com/pingSubhajit/eden/commits/main/apps/web/src/pages/privacy.md).

## Questions

Ask about this policy by [opening an issue](https://github.com/pingSubhajit/eden/issues) on GitHub. Issues are public, so don’t include anything personal. For anything you’d rather not post in public, use [private vulnerability reporting](https://github.com/pingSubhajit/eden/security/advisories/new).

GitHub handles what you send it under [its own privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement). We use what you send only to answer you and to improve Eden.

The [Terms of Use](/terms) cover the rest of how you use Eden and this website.
