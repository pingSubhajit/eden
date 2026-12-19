import type { ArticleKey } from "./articles";

interface Page {
  lead: string;
  sections: [heading: string, ...paragraphs: string[]][];
}

export const guide: Record<ArticleKey, Page> = {
  people: {
    lead: "My mother sent me a photo of a bird. A blue smudge on a wire, a little white at the throat. “What’s this one called?”",
    sections: [
      [
        "How a morning fills up",
        "I opened a field guide. Then a second one, because the first showed the bird from the wrong side. By the time I wrote back, we’d made plans to visit the gardens on Saturday. I had a map, a train timetable, a page about the old ferry and three nearly identical pictures of kingfishers open on my Mac.",
        "I knew exactly which picture I wanted to send her. It was the one where the bird had turned its head. What I could see along the top of my screen was a row of tiny, identical birds.",
      ],
      [
        "A little room for the title",
        "That’s the sort of thing we built Eden for. We put the tabs down the side so each could keep its name. We made it possible to look at a page without leaving the one you’re on. And we gave the pages you still need on Saturday a place to wait together.",
        "Some of the decisions came from the other end of the day. Standing at the station with one hand full, I want to find the timetable I had open at breakfast. I’m unlikely to have remembered to send it to myself.",
      ],
      [
        "How to read this book",
        "The tabs in this window are the book. Open a group in the sidebar to see a chapter, or follow the link at the foot of each page to read in order. On a phone, tap the page first to scroll inside it.",
        "You can try moving tabs and folding groups right here. The keyboard shortcuts and Settings paths in the chapters are for the installed Mac app. We’ll take the phone along when we leave for the station.",
      ],
    ],
  },
  column: {
    lead: "Open two pictures of the same bird. Leave the better one in front. Now try to check the other picture without losing sight of the first.",
    sections: [
      [
        "Look before you switch",
        "On the Mac, move the pointer down the column and let it rest on the other tab. A small picture of the page appears. Move away and it goes away too. If you were looking for the photograph with the white throat, that glimpse may be enough.",
        "Click the title to bring that page forward. Control-Tab takes you back through the tabs you’ve used recently. It’s a useful pair of keys when the two pages you’re comparing happen to be at opposite ends of the column.",
      ],
      [
        "Read the column from the top",
        "The little squares at the top are pins. Under them there’s room for pins with names, folders and pages from other devices. A thin line separates those from the tabs you open as you go. Look below it for New tab.",
        "Drag a tab by its title to change its place. If the useful part of a long title keeps getting cut off, pull the inner edge of the column towards the page to make it wider. You can also give the tab a name of your own with Rename Tab.",
      ],
      [
        "Give the photograph the whole window",
        "Press ⌘S to put the sidebar away. The photograph gets the width of the window and the tabs keep their order. Press ⌘S again to bring them back.",
        "If you came here to save a copy of the page, choose File › Save Page As. That familiar pair of keys does a different job in Eden.",
      ],
    ],
  },
  field: {
    lead: "Sometimes you know the address. More often you know three words from a title, or you can only describe the thing you saw.",
    sections: [
      [
        "Start with what you remember",
        "Press ⌘T on your Mac and type “kingfisher”. Pause before you press Return. If one of the results is the guide you already have open, choose that tab. You’ll be back at the picture you were studying, with the rest of the page where you left it.",
        "Try this in the preview by clicking New tab and typing “reading”. The field can find a whole chapter by its name as well as an individual article by its title.",
      ],
      [
        "Decide what to do with the page in front",
        "Use ⌘L when you’re ready to go somewhere else in this tab. It selects the address so you can replace it. Enter a web address to go there directly, or type a question like “which kingfisher has a red bill” to search the web.",
        "If the photograph is your only clue, keep it open. Start with ⌘T instead. Then you can check a promising answer against the original without having to find it again.",
      ],
      [
        "Choose who gets the question",
        "Open Settings › Browsing and look for Search with. That’s where you choose the search engine that receives a question when you submit it.",
        "Search suggestions start on. Your engine can receive words while you’re still typing. Turn suggestions off in Settings › Browsing and you can still find an open tab by typing part of its name.",
      ],
    ],
  },
  pins: {
    lead: "The river ferry has a winter timetable, a summer timetable and a little page that always points to the right one. Pin the little page.",
    sections: [
      [
        "Choose an address worth returning to",
        "A pin gives one address a home in the sidebar. On the Mac, open the page you want to keep and press ⌘D. Its title moves above the line. Next time you need it, click that row.",
        "It’s worth looking at the address before you press the keys. A link to today’s departures might have today’s date tucked into it. Try opening it in a second tab. If it always takes you back to Tuesday, go up a page and pin the timetable picker instead.",
      ],
      [
        "A square or a name",
        "For a site you recognise by its picture alone, choose Tabs › Pin Tab on an ordinary tab. You’ll get a square at the top of the column. For three different pages from the railway, use Pin Tab as Row, the ⌘D form. You’ll want those names.",
        "A folder keeps several pins under one heading. In this preview, open Worth keeping above the line. The last page of this book lives there. Fold the folder again and the page is still easy to reach.",
      ],
      [
        "When you’re finished",
        "Closing the tab for a pin leaves the pin where it is. That’s useful for a page you visit briefly every morning. To stop keeping it, open the pin and press ⌘D again. The page stays open as an ordinary tab.",
        "The difference matters across devices. Your pins travel with you through iCloud, so unpinning a page changes the list on your other devices too.",
      ],
    ],
  },
  groups: {
    lead: "The timetable, the garden map and the page with the ferry fare have one thing in common. We’ll need all three on Saturday.",
    sections: [
      [
        "Put the first two together",
        "On a Mac, press ⌃⌘N to make a group. Give it a name you’ll recognise in a hurry. “Saturday” works better for us than “Links”. Drag the map and the timetable into the group, then click the heading to fold them away.",
        "Open the group again and choose the map. Press ⌥⌘T to start a new tab in that group. Look up the ferry fare there. That saves you a small job later, when you’ve forgotten which of the six tabs you just opened had the fare in it.",
      ],
      [
        "Give someone else the same set",
        "Put the pages in the order a person coming from the station would need them. Right-click the group heading and choose Copy All Links. Paste into a message and you’ll see one address per line.",
        "Read through the addresses before sending. A link to a ticket in your account may ask the other person to sign in. The public page with the sailing times is usually more useful.",
      ],
      [
        "Clear the rest of the desk",
        "Clear on the line above the tabs closes the loose ones. Your groups and pins stay put. If you missed a page, press ⇧⌘T straight away to bring the batch back together.",
        "On Sunday, right-click Saturday and choose Separate Tabs to keep the pages open without their heading. Choose Close Group if you’re finished with the lot.",
      ],
    ],
  },
  spaces: {
    lead: "At six on Friday, I’d like to put work away. On Monday I’d quite like to find it exactly as I left it.",
    sections: [
      [
        "When a group isn’t enough",
        "A group folds up inside the column you’re looking at. A space changes the whole column. It has its own tabs, pins and groups. That makes a space a good home for work you return to every week.",
        "On the Mac, choose Spaces › New Space and give it a name. If the command is dimmed, look for Spaces in Settings and turn it on. Start with a single useful pin in the new space. Switch back and check that your Saturday group is still in the original one.",
      ],
      [
        "Move a whole project",
        "If the Saturday outing turns into a weekly bird count, you can take its pages with you. Right-click the group, choose Move Group to Space and pick a destination. The pages arrive together under the same heading.",
        "Use ⌃1 and ⌃2 to switch between your first two spaces. If the entire desktop changes, macOS has those keys assigned to Mission Control. The Spaces menu still works.",
      ],
      [
        "When the sign-in matters",
        "Two spaces in the same profile can use the same sign-in. That’s handy when the bird count and your personal calendar both use your own account.",
        "For a separate work account, search Settings for Profiles and choose New Profile. A profile has its own cookies, sign-ins and history. Passwords, extensions and settings are shared across profiles. Keep that distinction in mind on a Mac other people use.",
      ],
    ],
  },
  reader: {
    lead: "There’s a lovely account of the old ferry in the local paper. I went looking for the name of the landing and ended up reading about the man who used to light the lamps.",
    sections: [
      [
        "Settle in",
        "On a page with an article, choose View › Reading Mode or press ⇧⌘R. Eden picks out the story and lays it out in a single column. Use the switch in the corner to choose a light page, a dark one, or the same appearance as your window. Eden remembers for the next story.",
        "Try Reading Mode on this page through the preview’s site controls. Notice how much sooner the first paragraph comes into view without the illustration. Leave Reading Mode to see the picture again.",
      ],
      [
        "Find a passage",
        "Press ⌘F and enter a distinctive word. “Landing” turns up much less often than “river”. Use ⌘G to step through the matches and ⇧⌘G to go back one. Read a sentence on either side of a match before you decide you’ve found the right place.",
        "A ferry timetable or an interactive map may have very little running text for Eden to extract. Stay on the original page when you need its buttons, diagrams or forms.",
      ],
      [
        "Put the map beside the story",
        "With the story in front on your Mac, hold Option and click the map’s tab. Split View puts the pages side by side. You can follow the old route down the river while you read, without having to remember which bend came after the bridge.",
        "Choose Tabs › Separate Pages when you’re through. Both pages stay open so you can come back to either one.",
      ],
    ],
  },
  blocker: {
    lead: "The ferry company has a box asking you to join its mailing list. It sits directly over the last boat home.",
    sections: [
      [
        "Hide the box",
        "On your Mac, press ⇧⌘H. Move the pointer over the box and watch the outline. If it reaches all the way around the timetable too, move a little further in. Click when the outline encloses just the part you want gone.",
        "Eden remembers what to hide on that site. On your next visit it applies the rule as the page starts to draw. The rule lives on this Mac, so the same box can still appear on your phone.",
      ],
      [
        "Put something back",
        "A week later you decide you’d quite like to hear about cancelled sailings. Open the site and press ⇧⌘U for Hidden on This Site. Remove the rule for the box. You can also do this when the site changes its layout and an old rule starts hiding the wrong thing.",
        "Hiding a question leaves it unanswered. If a page needs a choice from you before it will let you carry on, bring the box back and make that choice on the page.",
      ],
      [
        "When part of a site won’t load",
        "Eden’s ad and tracker blocker works earlier. WebKit checks a request against its rules and can stop it before it goes out. Occasionally a useful part of a site, like the ticket picker, depends on something that got blocked.",
        "In an ordinary tab, open Site Controls beside the address and turn off Block Ads and Trackers for that site. The page reloads. If the picker still doesn’t work, turn the blocker back on there.",
      ],
    ],
  },
  history: {
    lead: "You’ve just closed the page with the directions. Or perhaps you closed it on Wednesday. Or perhaps what you remember looking at was a file.",
    sections: [
      [
        "The tab you just closed",
        "Press ⇧⌘T on your Mac. The last tab you closed comes back. If you used Clear, that one shortcut brings the loose tabs back together. It’s worth trying before you start reconstructing a morning’s work.",
        "Back solves a different problem. If you followed a link and the directions vanished from the tab you’re still looking at, use Back in that tab. You can go forward again to the page you followed the link to.",
      ],
      [
        "The page you saw on Wednesday",
        "Open History with ⌘Y. Search for a fragment of the title or the name of the site. You may remember the page as “the way in by the big tree” when the gardens call it “Visitor information”. A few letters from the address can be a better clue.",
        "When you find it, check the date on the page itself. History gets you back to an address. The people who run the gardens may have changed what’s there since Wednesday.",
      ],
      [
        "The map you downloaded",
        "Press ⇧⌘J to open Downloads. Look for the file and use the folder button to get to your downloads on the Mac. If the site replaced its map overnight, the copy you saved may still show the old gate.",
        "For the trip, keep the current visitor page in Saturday and save the map on the device you’ll carry. A synced tab gives you a way back to the site. You’ll still need a connection to load it.",
      ],
    ],
  },
  commute: {
    lead: "The train is moving. You’re holding the rail with one hand and looking for the time of the last ferry with the other.",
    sections: [
      [
        "Start at the bottom",
        "Tap the address at the bottom of the iPhone screen. Type a few letters of the ferry company’s name. If you left the timetable open on your Mac and the devices have synced, look for it among the suggestions. Tap the result to open it here.",
        "If you’d like to keep the page you’re on, tap Tabs first and use the plus button to open a fresh tab. A new tab is also the place to look for the page you were just reading on your Mac.",
      ],
      [
        "Find the right card",
        "Tap Tabs. The page shrinks into its place in a deck of cards. Each space has its own set. Look for the shape of the page, the coloured line along the river or the neat columns of sailing times. Tap the card to return to it.",
        "When the pictures all look alike, use the search field in the overview. A short piece of the title is often enough. Other Devices is where you can look through the tabs on your Mac even if you can’t remember a word of the title.",
      ],
      [
        "On a larger screen",
        "On iPad, look down the sidebar for your tabs. The extra width leaves room for their names beside the page. You’ll find the other devices there too.",
        "In this preview, try the overlapping squares at the foot of the phone and look at the Mac tabs. Pick the picture of the kingfisher to open the article about the address field.",
      ],
    ],
  },
  sync: {
    lead: "I used to have a conversation with myself made up entirely of links. On the train I’d open it and try to guess which of four addresses was the map.",
    sections: [
      [
        "Set the devices up once",
        "Sign in to iCloud with the same Apple Account on both devices. On the Mac, open Eden’s Settings › General and check Sync with iCloud. Use the Personal profile when you’re looking for pages from an iPhone or iPad. Other Mac profiles sync separately.",
        "Open a page on the phone. Back on the Mac, look below the pins for the phone’s name and open that group. The list follows the space you’re in. If you can see the phone but the map is missing, check which space you used on the phone.",
      ],
      [
        "What arrives",
        "Eden keeps a list of open tabs, a small preview of the page in front and up to twelve recently closed pages per device. History, spaces, pins, their folders and settings travel through your private iCloud database too.",
        "A pin you make for the gardens on both devices can become one pin on each. You can keep a small set of everyday pages without maintaining a second list for the phone.",
      ],
      [
        "What you may still have to do",
        "Open a ticket page from your Mac on the phone and the railway may ask you to sign in again. The address travelled. The cookie that told the railway who you were stayed on the Mac.",
        "Give a device that’s been asleep or offline a chance to catch up. For something you’ll need at the gate, open the page on the phone before you leave and check that you can actually see the ticket.",
      ],
    ],
  },
  carry: {
    lead: "There are three slightly different things I mean when I say I want a page on my phone. I want to keep reading now, have it ready for later, or rescue something I just closed.",
    sections: [
      [
        "Keep reading now",
        "Open a new tab on iPhone and look for Continue from your Mac. Tap the page. Eden brings it into the space it came from and tries to put you back where you stopped, in Reading Mode if you were using it. If the page is already open here, Eden can take you to that tab.",
        "A page can change between visits. If your place is a little off, search the page for a phrase you remember. In the story about the ferry, I’d try “lamps”.",
      ],
      [
        "Have the page waiting",
        "On the Mac, drag the map’s tab onto the phone’s group in the sidebar. At its next sync the phone opens the page in the background. Whoever is holding it can finish what they’re reading.",
        "Take care with the cross beside a tab under a device’s name. It asks that device to close the tab at its next sync. To get the list out of sight, fold the group by its heading instead.",
      ],
      [
        "Catch a recent close",
        "A new tab on iPhone can also offer pages you closed on your Mac in the last ten minutes. Look there if you shut the timetable just as you were leaving.",
        "Handoff offers the title and address of the page in front to nearby devices. Eden turns it on by default on Mac and leaves it off on iPhone and iPad. Check General in Eden’s settings and the system Handoff setting. Private tabs stay out of it.",
      ],
    ],
  },
  private: {
    lead: "I wanted to buy my mother a pair of binoculars. We’d spent the morning looking at birds together on my Mac. The next time I typed “bi”, I wanted the surprise to survive.",
    sections: [
      [
        "Start with a fresh tab",
        "On the Mac, choose File › New Private Tab or press ⇧⌘N before you start looking. The private tab has its own cookies. A shop that knows you in an ordinary tab may ask you to sign in here.",
        "Open the product page in that tab. Its address stays out of your browsing history, your other devices’ lists of tabs and Handoff. You can leave the ordinary tabs for the outing open alongside it.",
      ],
      [
        "Finish the visit",
        "Close the private tab with ⌘W when you’re done. Eden lets go of that tab’s site data. A private page won’t be waiting in the list of tabs you can reopen, so check that you’ve got anything you need before you close it.",
        "A file you deliberately save is still a file on your Mac. A receipt in Downloads, an order confirmation in a shared inbox or a parcel on the doorstep can give the game away.",
      ],
      [
        "What the shop knows",
        "The shop still receives your visit. Sign in there and it can associate an order with your account. Closing the tab has no effect on the order, the delivery address you gave the shop or the messages it sends you.",
        "That’s the question to ask before you start. Is it the next person sitting at this Mac you’re thinking of, or the service at the other end of the visit? A private tab helps with the first.",
      ],
    ],
  },
  privacy: {
    lead: "Take one ordinary action, opening a map on your Mac, and follow the address. Who gets a copy? What would you find on your phone tomorrow?",
    sections: [
      [
        "The site you visit",
        "Your Mac asks the site for the map. It may also fetch the site’s icon and the images the page needs. If you found the map through a search, your chosen search engine received the question you submitted.",
        "Search suggestions are on by default. If you type “ferry times”, your search engine can see those words before you press Return. With iCloud sync on, switching suggestions off here turns them off on your other devices too. A separate setting, Proxy, routes requests through another service. It starts off.",
      ],
      [
        "The devices you own",
        "With Sync with iCloud on, the map’s address can appear in history and in the list of open tabs on your other devices. A small preview of the page in front can travel too. Eden uses your private iCloud database. There’s no Eden account to create, and Eden sends us no browsing telemetry.",
        "Handoff is a separate choice. With it on, the title and address of the page in front can be offered to nearby devices through Apple. Check both settings if you’re deciding where a page should appear.",
      ],
      [
        "What stays on the Mac",
        "Passwords you save in Eden live in the macOS keychain. Site cookies, full-size pictures of pages and your rules for hiding parts of sites stay local. You may see the map on another device and still have to sign in to see your saved places.",
        "For a useful check, open an ordinary public page on the Mac and find it on your phone. Then open a different page in a private tab. That second title should never join the first in the phone’s list.",
      ],
    ],
  },
  garden: {
    lead: "We saw the bird before we got to the gardens. It was sitting on a length of black cable just above the ticket window.",
    sections: [
      [
        "The last page we opened",
        "My mother found it first. She’d been looking at the wire while I was trying to get the map the right way up. The bird turned, and for a second we could see the whole white bib, the chestnut head and the enormous red bill.",
        "We opened the photograph from that first morning. A white-throated kingfisher. Then we put the phone away and stood there until the man inside the ticket window asked if we were going anywhere.",
      ],
      [
        "What to keep",
        "At home I opened Saturday one last time. I pinned the page with the birds of the river and closed the group. The ferry fares, the route from the station and the opening hours had done their jobs.",
        "I left the story about the lamps open. Halfway down there’s a photograph of the landing in the rain. I want to ask my mother if she remembers it looking like that.",
      ],
      [
        "A place to come back to",
        "That’s why the name Eden stuck. In a garden somebody has thought about where a path should turn, how far apart to put the benches and which tree will give you shade in the afternoon. You can spend a very good day there without giving any of those decisions a thought.",
        "We’d like the same for the small part of your day you spend with the browser itself. A title you can read, a place held for you, a way to put things away. The rest of the day is yours.",
      ],
    ],
  },
};
