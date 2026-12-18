import {
  current,
  domain,
  essays,
  names,
  other,
  site,
  type Device,
  type Session,
  type Tab,
  type Group,
} from "./session.ts";

const paths = {
  editName: "M4 16 16 4l4 4L8 20H4ZM13 7l4 4",
  back: "M15 5l-7 7 7 7",
  forward: "M9 5l7 7-7 7",
  reload: "M19 9a7.5 7.5 0 1 0 .3 5M19 4v5h-5",
  close: "M6 6l12 12M6 18L18 6",
  plus: "M4 12h16M12 4v16",
  controls: "M3 6h10m4 0h4M3 12h4m4 0h10M3 18h12m4 0h2M13 4v4M8 10v4m9 2v4",
  copy: "M10 14l4-4m-4-2 3-3a4.25 4.25 0 1 1 6 6l-3 3m-2 2-3 3a4.25 4.25 0 1 1-6-6l3-3",
  phone: "M8 2h8q2 0 2 2v16q0 2-2 2H8q-2 0-2-2V4q0-2 2-2M10 4h4m-3 16h2",
  mac: "M3 18V5h18v13M1 19h22",
  home: "M2 11l10-9 10 9m-17-2v12h5v-7h4v7h5V9",
  folder: "M2 10l4-5h12l4 5v8q0 2-2 2H4q-2 0-2-2ZM2 12h6l2 3h4l2-3h6",
  pin: "M15 3l6 6m-7-5L8 9l-4 1 10 10 1-4 5-6M9 15l-6 6",
  tabs: "M5 15H3V3h12v2M9 8h10q2 0 2 2v9q0 2-2 2h-9q-2 0-2-2v-9q0-2 2-2",
  more: "M5 12h.1M12 12h.1M19 12h.1",
  search: "M17 10A7 7 0 1 1 3 10a7 7 0 0 1 14 0ZM15 15l6 6",
  reader: "M5 2h10l4 4v16H5ZM9 9h6m-6 4h6m-6 4h4",
  send: "M12 15V2m-5 5 5-5 5 5M7 10H4v11h16V10h-3",
  check: "M3 12l6 6L21 5",
  history: "M3 4v6h6M3 10a9 9 0 1 1 1 7m8-10v5l4 2",
  globe:
    "M22 12A10 10 0 1 1 2 12a10 10 0 0 1 20 0M2 12h20M12 2q-9 10 0 20 9-10 0-20Z",
  grid: "M3 3h7v7H3ZM14 3h7v7h-7ZM3 14h7v7H3ZM14 14h7v7h-7Z",
  muted: "M4 5l16 14M9 5q2-1 3-1 6 0 10 8l-3 4M5 8l-3 4q6 10 14 6",
  sidebar: "M2 4h20v16H2ZM9 4v16",
  down: "M5 9l7 7 7-7",
  duplicate: "M4 15V3h12M8 8h13v13H8Z",
};
export type Icon = keyof typeof paths;
export function icon(name: Icon) {
  return `<svg class="glyph" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${name === "more" ? 3.25 : 1.85}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="${paths[name]}"/></svg>`;
}
// Eden's own mark, from public/logomark.svg, for the journal in the preview.
export const logomark =
  "M20 168V162A162 162 0 0 1 344 162V168H280V162A98 98 0 0 0 84 162V168ZM0 172H104V192H0ZM7 196H97V202H7ZM7 206H97L91 218V378H13V218ZM7 382H97V388H7ZM0 392H104V412H0ZM260 172H364V192H260ZM267 196H357V202H267ZM267 206H357L351 218V378H273V218ZM267 382H357V388H267ZM260 392H364V412H260Z";
export const escape = (s: string) =>
  s
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
export function mark(key: string) {
  const name = site(key).icon;
  if (name === "globe") return icon("globe");
  if (name === "journal")
    return `<svg class="favicon journal" viewBox="0 0 20 20" aria-hidden="true"><rect width="20" height="20" rx="5" fill="currentColor"/><svg x="5" y="4.4" width="10" height="11.2" viewBox="0 0 364 412"><path fill="#fffbee" d="${logomark}"/></svg></svg>`;
  if (name === "commute" || name === "garden")
    return `<svg class="favicon ${name}" viewBox="0 0 20 20" aria-hidden="true"><rect width="20" height="20" rx="5" fill="currentColor"/>${name === "garden" ? '<path fill="#f6e9ba" d="M4 16Q4 5 16 4Q15 16 4 16"/>' : '<circle cx="10" cy="10" r="5" fill="#ffe5af"/>'}</svg>`;
  return `<img draggable="false" alt="" class="favicon ${name}" src="/preview/${name}.${name === "mail" || name === "store" ? "ico" : "png"}"/>`;
}
export function button(
  act: string,
  label: string,
  symbol: Icon,
  disabled = false,
  attrs = "",
) {
  return `<button type="button" data-act="${act}" title="${escape(label)}" aria-label="${escape(label)}" ${disabled ? "disabled" : ""} ${attrs}>${icon(symbol)}</button>`;
}
export function option(act: string, label: string, symbol: Icon, attrs = "") {
  return `<button class="option" data-act="${act}" ${attrs}>${icon(symbol)}<span>${escape(label)}</span></button>`;
}
export function tile(key: string, name?: string) {
  const title = escape(name || site(key).title);
  return `<button type="button" data-act="pin-open" data-key="${escape(key)}" title="${title}" aria-label="${title}">${mark(key)}<span>${title}</span></button>`;
}
export function row(
  key: string,
  act: string,
  attrs = "",
  subtitle = "",
  title = site(key).title,
) {
  return `<button class="item" data-act="${act}" data-key="${escape(key)}" ${attrs}>${mark(key)}<span>${escape(title)}${subtitle ? `<small>${escape(subtitle)}</small>` : ""}</span></button>`;
}
export function nav(t: Tab) {
  return (
    button("back", "Back", "back", !t.index) +
    button("forward", "Forward", "forward", t.index === t.stack.length - 1) +
    button("reload", "Reload", "reload", !current(t).key)
  );
}
export function groupMenu(g: Group) {
  const kind = g.kept ? "Folder" : "Group";
  const swatches = [
    "stone",
    "sage",
    "sky",
    "heather",
    "ochre",
    "rose",
    "madder",
    "umber",
  ]
    .map(
      (c) =>
        `<button data-act="colour" data-colour="${c}" aria-label="${c}" aria-pressed="${g.colour === c}"></button>`,
    )
    .join("");
  return `<div class="popup" data-folder="${g.id}">
    <div class="menu-head">${icon("folder")}<span>${escape(g.name)}</span>${button("dismiss", "Dismiss", "close")}</div>
    <div class="swatches">${swatches}</div>
    ${option("rename-group", "Rename " + kind, "editName")}
    ${g.kept ? "" : option("group-tab", "New Tab in Group", "plus")}
    ${option(g.kept ? "new-folder" : "empty-group", "New " + kind, "folder")}
    ${option("toggle-group", (g.open ? "Collapse " : "Expand ") + kind, g.open ? "down" : "forward")}
    ${option("copy-group", "Copy All Links", "copy")}
    ${option("separate", g.kept ? "Delete Folder" : "Separate Tabs", "tabs")}
    ${g.kept ? "" : option("duplicate-group", "Duplicate", "duplicate") + option("close-group", "Close Group", "close")}
  </div>`;
}

export function tabMenu(d: Device, t: Tab, s: Session, hidden: boolean) {
  const page = current(t),
    pinned = s.pins.find((p) => p.key === (t.pin ?? page.key));
  return `<div class="menu-head">${mark(page.key)}<span>${escape(site(page.key).title)}</span>${button("dismiss", "Dismiss", "close")}</div>
 ${t === s.active(d) ? `<div class="menu-nav">${nav(t)}${button("new", "New tab", "plus")}</div>` : ""}
 ${
   page.key
     ? option("send", "Send to " + names[other(d)], other(d)) +
       (pinned
         ? option("unpin", "Unpin", "pin")
         : option("pin", "Pin Tab", "pin")) +
       (d === "mac" && pinned?.kind !== "row"
         ? option("row-pin", "Pin Tab as Row", "sidebar")
         : "") +
       (d === "mac"
         ? s.groups
             .filter((g) => g.kept && g.id !== pinned?.group)
             .map((g) =>
               option(
                 "file",
                 "Move to " + g.name,
                 "folder",
                 `data-folder="${g.id}"`,
               ),
             )
             .join("")
         : "") +
       (d === "mac" && !t.pin
         ? option("make-group", "New Group from Selection", "folder") +
           s.groups
             .filter((g) => !g.kept && g.id !== t.group)
             .map((g) =>
               option(
                 "file",
                 "Move to " + g.name,
                 "folder",
                 `data-folder="${g.id}"`,
               ),
             )
             .join("") +
           (t.group ? option("loose", "Remove from Group", "tabs") : "") +
           option("rename-tab", "Rename Tab", "editName")
         : "") +
       option("copy", "Copy Link", "copy") +
       (essays.includes(page.key)
         ? option(
             "reader",
             page.reader ? "Leave Reading Mode" : "Reading Mode",
             "reader",
           ) +
           (t === s.active(d)
             ? option("find", "Find on Page", "search") +
               option(
                 hidden ? "restore-page" : "hide-page",
                 hidden ? "Show Hidden Elements" : "Hide Elements…",
                 "muted",
               )
             : "")
         : "") +
       option("duplicate", "Duplicate Tab", "duplicate")
     : ""
 }
 ${option("history", "History", "history")}${option("close", t.pin ? "Close Pin" : "Close Tab", "close")}`;
}
export function phoneBar(t: Tab) {
  const key = current(t).key;
  return `${button("back", "Back", "back", !t.index)}
 <div class="pill"><button data-act="edit" aria-label="Edit address">${key ? mark(key) : ""}<span>${escape(domain(key)) || "Search or enter address"}</span></button>${key ? button("reload", "Reload", "reload") : ""}</div>
 ${button("deck", "Tabs", "tabs")}`;
}
