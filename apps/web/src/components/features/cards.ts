import type { Icon } from "../preview/ui";

export const cards = [
  {
    id: "groups",
    name: "Tab groups",
    icon: "folder",
    action: "Fold the Saturday group",
    lead: "Fold Saturday’s plans",
    detail: " away until Saturday.",
  },
  {
    id: "continue",
    name: "iCloud sync",
    icon: "phone",
    action: "Open the Mac article on iPhone",
    lead: "Finish the story",
    detail: " you started on your Mac.",
  },
  {
    id: "reader",
    name: "Reading Mode",
    icon: "reader",
    action: "Show only the article",
    lead: "Settle in with the article.",
    detail: " Leave the rest of the page behind.",
    shortcut: "⇧⌘R",
  },
  {
    id: "pins",
    name: "Pinned tabs",
    icon: "pin",
    action: "Pin the balloon rides tab above the line",
    lead: "Keep the pages",
    detail: " you visit every morning within reach.",
    shortcut: "⌘D",
  },
  {
    id: "hide",
    name: "Hide elements",
    icon: "muted",
    action: "Hide the sign-up box",
    lead: "Hide that sign-up box once.",
    detail: " It stays gone.",
    shortcut: "⇧⌘H",
  },
  {
    id: "find",
    name: "Tab search",
    icon: "search",
    action: "Find the open moonrise tab",
    lead: "Remember a word from the title?",
    detail: " That’s enough.",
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
