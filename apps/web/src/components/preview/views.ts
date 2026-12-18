import { linkArrow } from "../linkArrow.ts";
import { type ArticleKey } from "../articles.ts";
import {
  current,
  domain,
  essays,
  matches,
  loose,
  names,
  other,
  site,
  tiles,
  type Group,
  type Device,
  type Session,
  type Tab,
} from "./session.ts";
import { columnItems, members, itemKey, type Item } from "./column.ts";
import { button, escape, icon, mark, option, row, tile } from "./ui.ts";

export const tileCapacity = (width: number) =>
  Math.min(4, Math.max(1, Math.floor((width - 16) / 46)));

export type Piece = { key: string; html: string; children?: Piece[] };

// Selection and folding change in place. Neither belongs in the markup
// used to decide whether a row needs to be created again.
export function sidebar(s: Session, width: number): Piece[] {
  const { tiles: pins, kept, tabs } = columnItems(s);
  const capacity = tileCapacity(width);
  const count = Math.ceil(pins.length / capacity);
  const grid: Piece[] = [];
  let from = 0;
  for (let i = 0; i < count; i++) {
    const n = Math.ceil((pins.length - from) / (count - i));
    grid.push({
      key: "tiles:" + i,
      html: `<div class="tiles" style="--slots:${count === 1 ? Math.max(3, n) : n}"></div>`,
      children: pins
        .slice(from, from + n)
        .map((p) => ({ key: itemKey(p), html: tile(p.key, p.name) })),
    });
    from += n;
  }
  function group(g?: Group): Piece {
    const label = g?.name ?? "iPhone";
    const glyph = g
      ? '<svg class="glyph folder-symbol" viewBox="0 0 20 20" fill="currentColor" aria-hidden="true"><path opacity=".45" d="M1 4Q1 2 3 2H8L10 4H17Q19 4 19 6V16Q19 18 17 18H3Q1 18 1 16Z"/><rect class="cover" x="1" y="6" width="18" height="12" rx="1.7"/></svg>'
      : icon("phone");
    const children: Piece[] = [
      {
        key: "label",
        html: `<button class="group-label" data-act="${g ? "folder" : "remote"}">${glyph}<span>${escape(label)}</span>${icon("forward")}</button>`,
      },
    ];
    const rows = g
      ? members(s, g).map(piece)
      : s.windows.phone.tabs
          .filter((t) => current(t).key)
          .map((t) => ({ key: "remote:" + t.id, html: tabRow(t, true) }));
    if (!g && !rows.length)
      rows.push({ key: "empty", html: "<small>No open tabs</small>" });
    for (const member of rows)
      children.push({
        key: "fold:" + member.key,
        html: '<div class="fold-row"><div class="fold-clip"></div></div>',
        children: [member],
      });
    return {
      key: g ? itemKey(g) : "remote",
      html: `<div class="group" ${g ? 'data-group="' + g.id + '"' : 'data-drop="phone"'}></div>`,
      children,
    };
  }
  function piece(item: Item): Piece {
    if ("kept" in item) return group(item);
    return {
      key: itemKey(item),
      html:
        "key" in item
          ? row(item.key, "pin-open", "", "", item.name)
          : tabRow(item, false),
    };
  }
  return [
    ...grid,
    {
      key: "kept",
      html: '<div class="kept"></div>',
      children: [group(), ...kept.map(piece)],
    },
    {
      key: "divider",
      html: `<div class="keep-line"><hr/>${s.windows.mac.tabs.some((t) => loose(t) && current(t).key) ? '<button data-act="clear-tabs" title="Close ungrouped tabs">Clear</button>' : ""}</div>`,
    },
    { key: "new", html: option("new", "New tab", "plus") },
    ...tabs.map(piece),
  ];
}
function tabRow(t: Tab, remote: boolean) {
  const { key } = current(t);
  const title = t.name || site(key).title;
  return `<div class="${remote ? "device-row" : "tab-row"}" data-id="${t.id}">${row(key, remote ? "pickup" : "select", "", "", title)}
 ${remote ? "" : button("menu", "Tab options", "more")}${button(remote ? "remote-close" : "close", "Close " + title, "close")}</div>`;
}

export function start(s: Session, d: Device) {
  const from = other(d),
    source = s.active(from),
    page = current(source);
  return `<div class="start"><i class="mark"></i><div>
 ${page.key ? `<button class="continue" data-act="pickup" data-id="${source.id}">${icon(from)}<span><small>Continue from ${names[from]}</small>${escape(site(page.key).title)}${page.scroll > 0 ? `<small>${Math.round(page.scroll * 100)}% read</small>` : ""}</span>${icon("forward")}</button>` : ""}
 ${s.pins.length ? `<h4>Pins</h4><div class="pin-list">${s.pins.map((p) => tile(p.key, p.name)).join("")}</div>` : ""}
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
        .map((p) => tile(p.key, p.name))
        .join("") || "No pins"
    }</div>`;
  return cards || '<span class="empty">No tabs here</span>';
}

// No sign-ins or third-party requests when a tile is selected. These local
// collections lead into the same guide as the address field.
const collections: Record<string, [string, [string, ArticleKey][]]> = {
  mail: [
    "Inbox",
    [
      ["A note from the people behind Eden", "people"],
      ["The link you sent yourself", "carry"],
      ["Before you sign up for anything", "privacy"],
    ],
  ],
  calendar: [
    "This week",
    [
      ["Mon · Read on the train", "carry"],
      ["Wed · Tidy the tab column", "column"],
      ["Sat · Nothing planned", "people"],
    ],
  ],
  video: [
    "Watch later",
    [
      ["A slow tour of the column", "column"],
      ["Moving a tab to your iPhone", "carry"],
      ["Hiding a cookie banner for good", "blocker"],
    ],
  ],
  code: [
    "Eden / Reading list",
    [
      ["why-eden.md", "people"],
      ["sync.md", "sync"],
      ["privacy.md", "privacy"],
    ],
  ],
  chat: [
    "Questions",
    [
      ["Where do my tabs go when I close them?", "history"],
      ["What leaves my Mac?", "privacy"],
      ["How do I hide a banner?", "blocker"],
    ],
  ],
  store: [
    "Saved for later",
    [
      ["A notebook for the train", "carry"],
      ["A reading lamp", "reader"],
      ["Earplugs for loud pages", "blocker"],
    ],
  ],
  drive: [
    "Flourish Planner",
    [
      ["Monday · Pick up on the phone", "carry"],
      ["Tuesday · Fold the old groups", "groups"],
      ["Wednesday · Read the privacy notes", "privacy"],
    ],
  ],
};
export function artwork(key: ArticleKey, className = "") {
  return `<svg class="${className}" aria-hidden="true"><use href="#art-${key}" width="100%" height="100%"/></svg>`;
}
export function collection(key: string) {
  const [title, items] = collections[key];
  return `<div class="collection"><div>${mark(key)}${site(key).title}<a href="${site(key).url}" target="_blank" rel="noopener noreferrer">Open site${linkArrow}</a></div>
 <div class="essay"><div class="location">Eden preview</div><h3>${title}</h3>
 ${items.map(([item, target]) => `<button data-act="visit" data-key="${target}">${artwork(target)}<span>${item}<small>${site(target).title}</small></span>${icon("forward")}</button>`).join("")}</div></div>`;
}
