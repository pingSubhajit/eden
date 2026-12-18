import {
  current,
  domain,
  essays,
  matches,
  names,
  other,
  site,
  tiles,
  type Device,
  type Session,
  type Tab,
} from "./session.ts";
import { button, escape, icon, mark, option, row, tile } from "./ui.ts";

export const tileCapacity = (width: number) =>
  Math.min(4, Math.max(1, Math.floor((width - 16) / 46)));

export function sidebar(
  s: Session,
  width: number,
  remote: boolean,
  folder: boolean,
) {
  const { mac, phone } = s.windows;
  const pins = s.pins.filter((p) => p.kind === "tile");
  // The native grid balances rows, so six pins form two rows of three.
  const capacity = tileCapacity(width);
  const count = Math.ceil(pins.length / capacity);
  let from = 0,
    grid = "";
  for (let i = 0; i < count; i++) {
    const n = Math.ceil((pins.length - from) / (count - i));
    grid += `<div class="tiles" style="--slots:${count === 1 ? Math.max(3, n) : n}">${pins
      .slice(from, from + n)
      .map((p) => tile(p.key))
      .join("")}</div>`;
    from += n;
  }
  const group = (toggle: string, title: string, open: boolean, phone = false) =>
    `<button class="group-label" data-act="${toggle}" aria-expanded="${open}">${icon(phone ? "phone" : "folder")}<span>${title}</span>${icon(open ? "down" : "forward")}</button>`;
  const rows = s.pins
    .filter((p) => p.kind === "row")
    .map((p) => row(p.key, "pin-open"))
    .join("");
  const projects = s.pins.filter((p) => p.kind === "folder");
  const remoteTabs = phone.tabs.filter((t) => current(t).key);
  return `${grid}<div class="kept">
 <div class="group" data-drop="phone">${group("remote", "iPhone", remote, true)}
 ${remote ? remoteTabs.map((t) => tabRow(t, true)).join("") || "<small>No open tabs</small>" : ""}</div>
 ${projects.length ? `<div class="group">${group("folder", "Personal Projects", folder)}${folder ? projects.map((p) => row(p.key, "pin-open")).join("") : ""}</div>` : ""}
 ${rows}</div><div class="keep-line"><hr/>${mac.tabs.some((t) => !t.pin && current(t).key) ? '<button data-act="clear-tabs" title="Close unpinned tabs">Clear</button>' : ""}</div>
 ${option("new", "New tab", "plus")}
 ${mac.tabs
   .filter((t) => !t.pin)
   .map((t) => tabRow(t, false))
   .join("")}`;
}
function tabRow(t: Tab, remote: boolean) {
  const { key } = current(t);
  const title = site(key).title;
  return `<div class="tab-row" data-id="${t.id}" ${remote ? "" : 'draggable="true"'}>${row(key, remote ? "pickup" : "select", `draggable="${!remote}"`)}
 ${remote ? "" : button("menu", "Tab options", "more")}${button(remote ? "remote-close" : "close", "Close " + title, "close")}</div>`;
}

export function start(s: Session, d: Device) {
  const from = other(d),
    source = s.active(from),
    page = current(source);
  return `<div class="start"><i class="mark"></i><div>
 ${page.key ? `<button class="continue" data-act="pickup" data-id="${source.id}">${icon(from)}<span><small>Continue from ${names[from]}</small>${escape(site(page.key).title)}${page.scroll > 0 ? `<small>${Math.round(page.scroll * 100)}% read</small>` : ""}</span>${icon("forward")}</button>` : ""}
 ${s.pins.length ? `<h4>Pins</h4><div class="pin-list">${s.pins.map((p) => tile(p.key)).join("")}</div>` : ""}
 <h4>Often Visited</h4>${[...new Set([...s.history, ...essays])]
   .slice(0, 4)
   .map((key) => row(key, "visit"))
   .join("")}
 ${s.windows[d].closed.length ? option("undo", "Reopen Closed Tab", "history") : ""}
 </div></div>`;
}

export function suggestions(
  s: Session,
  d: Device,
  query: string,
  isNew: boolean,
) {
  const visited = new Set<string>();
  const list: string[] = [];
  function add(key: string, kind: string, id?: number) {
    if (!key || visited.has(key) || !matches(key, query)) return;
    visited.add(key);
    list.push(
      row(
        key,
        kind,
        id ? `data-id="${id}"` : "",
        kind === "select"
          ? "Switch to Tab"
          : kind === "pickup"
            ? "Open from " + names[other(d)]
            : domain(key),
      ),
    );
  }
  if (isNew) {
    const t = s.active(other(d));
    add(current(t).key, "pickup", t.id);
  }
  for (const t of s.windows[d].tabs)
    if (t !== s.active(d)) add(current(t).key, "select", t.id);
  for (const t of s.windows[other(d)].tabs) add(current(t).key, "pickup", t.id);
  for (const key of [...essays, ...s.history, ...tiles, "drive"])
    add(key, "go");
  return list.join("");
}

export function deck(
  s: Session,
  mode: "tabs" | "remote" | "pins",
  query: string,
) {
  const source = mode === "remote" ? "mac" : "phone";
  const list = s.windows[source].tabs.filter(
    (t) =>
      matches(current(t).key, query) && (mode !== "remote" || current(t).key),
  );
  const cards = list
    .map((t) => {
      const key = current(t).key;
      const attrs = `data-id="${t.id}"`;
      return `<div class="deck-card" ${attrs}>
   <div class="card-head">${mark(key)}<span>${escape(site(key).title)}</span>${button(mode === "remote" ? "remote-close" : "close", "Close " + site(key).title, "close")}</div>
   <button class="card-face" data-act="${mode === "remote" ? "pickup" : "select"}" aria-label="${escape(site(key).title)}"><span data-thumb="${escape(key)}"></span></button>
   <div class="card-foot">${escape(domain(key)) || "New tab"}${mode === "remote" ? "" : button("menu", "Tab options", "more")}</div>
  </div>`;
    })
    .join("");
  if (mode === "pins")
    return `<div class="pin-list">${
      s.pins
        .filter((p) => matches(p.key, query))
        .map((p) => tile(p.key))
        .join("") || "No pins"
    }</div>`;
  return cards || '<span class="empty">No tabs here</span>';
}

// No sign-ins or third-party requests when a tile is selected. These local
// collections lead into the same set of pages as the address field.
const collections: Record<string, [string, string[]]> = {
  mail: [
    "Inbox",
    [
      "Postcard from the Dolomites",
      "A note from the lighthouse",
      "A weekend in Bavaria",
    ],
  ],
  calendar: [
    "Travel calendar",
    ["12 May · Boat rental", "18 May · Meet the ferry", "22 May · Forest walk"],
  ],
  video: [
    "Watch later",
    ["Rowing on Lago di Braies", "Sunset on Skye", "Rain in the pines"],
  ],
  code: ["Eden / Reading list", ["italy.md", "scotland.md", "germany.md"]],
  chat: [
    "Trip notes",
    [
      "Plan a quiet morning in Italy",
      "How to reach the lighthouse",
      "Find a walk near Hintersee",
    ],
  ],
  store: [
    "Saved for the trip",
    ["The lakes of northern Italy", "An island guide", "A field guide to firs"],
  ],
  drive: [
    "Flourish Planner",
    ["Day one · The lake", "Day two · The island", "Day three · The forest"],
  ],
};
export function collection(key: string) {
  const [title, items] = collections[key];
  return `<div class="collection"><div>${mark(key)}${site(key).title}<a href="${site(key).url}" target="_blank" rel="noopener noreferrer">Open site ↗</a></div>
 <div class="essay"><div class="location">Eden preview</div><h3>${title}</h3>
 ${items.map((item, i) => `<button data-act="visit" data-key="${essays[i]}"><svg aria-hidden="true"><use href="#art-${essays[i]}"/></svg><span>${item}<small>${site(essays[i]).title}</small></span>${icon("forward")}</button>`).join("")}</div></div>`;
}
