import type { Icon } from "../preview/ui";

export const cards = [
  {
    id: "groups",
    name: "Tab groups",
    icon: "folder",
    action: "Fold the Saturday group",
    lead: "Fold a group",
    detail: " without closing its tabs.",
  },
  {
    id: "continue",
    name: "iCloud sync",
    icon: "phone",
    action: "Open the Mac article on iPhone",
    lead: "Start on Mac.",
    detail: " Pick up where you left off on iPhone.",
  },
  {
    id: "reader",
    name: "Reading Mode",
    icon: "reader",
    action: "Show only the article",
    lead: "Read the story",
    detail: " without the page clutter.",
    shortcut: "⇧⌘R",
  },
  {
    id: "pins",
    name: "Pinned tabs",
    icon: "pin",
    action: "Pin the balloon rides tab above the line",
    lead: "Keep a page",
    detail: " above your everyday tabs.",
    shortcut: "⌘D",
  },
  {
    id: "hide",
    name: "Hide elements",
    icon: "muted",
    action: "Hide the sign-up box",
    lead: "Hide a banner.",
    detail: " It stays hidden on that site.",
    shortcut: "⇧⌘H",
  },
  {
    id: "find",
    name: "Tab search",
    icon: "search",
    action: "Find the open moonrise tab",
    lead: "Find an open tab",
    detail: " by typing part of its name.",
    shortcut: "⌘T",
  },
] as const satisfies readonly {
  id: string;
  name: string;
  icon: Icon;
  action: string;
  lead: string;
  detail: string;
  shortcut?: string;
}[];

export type Feature = (typeof cards)[number]["id"];
