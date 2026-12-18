import { places } from "../places.ts";

export type Device = "mac" | "phone";
export const other = (device: Device) => (device === "mac" ? "phone" : "mac");
export const names = { mac: "Mac", phone: "iPhone" };
export const tour = places.map((place) => place.view);
export const essays = [...tour, "pacific", "garden"];
export const tiles = ["mail", "calendar", "video", "code", "chat", "store"];
type Site = { title: string; url: string; icon: string; keywords?: string };
const catalog = new Map<string, Site>();
for (const place of places) {
  catalog.set(place.view, {
    title: place.title,
    keywords: place.name + " " + place.country,
    icon: "journal",
    url:
      "https://elsewhere.travel/" +
      place.name.toLowerCase().replaceAll(" ", "-"),
  });
}
for (const [key, title, url] of [
  ["pacific", "A day on the coast", "fieldnotes.example/pacific"],
  ["garden", "The winter garden", "botanical.example/winter"],
  ["mail", "Gmail", "mail.google.com"],
  ["calendar", "Calendar", "calendar.google.com"],
  ["video", "YouTube", "www.youtube.com"],
  ["code", "GitHub", "github.com/pingSubhajit/eden"],
  ["chat", "ChatGPT", "chatgpt.com"],
  ["store", "Amazon", "www.amazon.com"],
  ["drive", "Flourish Planner Free Download", "drive.google.com"],
])
  catalog.set(key, { title, url: "https://" + url, icon: key });
catalog.set("", { title: "New tab", url: "", icon: "globe" });

export function site(key: string): Site {
  const known = catalog.get(key);
  if (known) return known;
  return { url: key, title: new URL(key).hostname, icon: "globe" };
}
export const domain = (key: string) =>
  key ? new URL(site(key).url).hostname.replace(/^www\./, "") : "";
export function matches(key: string, query: string) {
  const { title, url, keywords } = site(key);
  return (title + " " + url + " " + (keywords ?? ""))
    .toLowerCase()
    .includes(query.trim().toLowerCase());
}
// Only explicit web addresses can reach the sandbox. A search stays local.
export function address(input: string) {
  const raw = input.trim();
  if (!/^(https?:\/\/|[^\s/:]+\.)/i.test(raw)) return;
  try {
    const url = new URL(/^https?:\/\//i.test(raw) ? raw : "https://" + raw);
    if (
      url.protocol !== "https:" ||
      url.username ||
      url.password ||
      !url.hostname.includes(".")
    )
      return;
    for (const [key, item] of catalog) {
      if (item.url && new URL(item.url).href === url.href) return key;
    }
    return url.href;
  } catch {
    return;
  }
}

export type Entry = { key: string; scroll: number; reader: boolean };
export type Tab = { id: number; stack: Entry[]; index: number; pin?: string };
export type Pin = { key: string; kind: "tile" | "row" | "folder" };
export const current = (tab: Tab) => tab.stack[tab.index];
const entry = (key: string): Entry => ({ key, scroll: 0, reader: false });
type WindowState = { tabs: Tab[]; selected: number; closed: Tab[] };
const windowState = (): WindowState => ({ tabs: [], selected: 0, closed: [] });

export class Session {
  windows = { mac: windowState(), phone: windowState() };
  pins: Pin[] = [
    ...tiles.map((key) => ({ key, kind: "tile" as const })),
    { key: "garden", kind: "folder" },
    { key: "drive", kind: "row" },
  ];
  history: string[] = [];
  private serial = 0;
  constructor() {
    for (const key of tour) this.create("mac", key);
    this.select("mac", this.windows.mac.tabs[0].id);
    this.create("phone", "pacific");
  }
  active(d: Device) {
    const w = this.windows[d];
    return w.tabs.find((t) => t.id === w.selected)!;
  }
  tab(d: Device, id: number) {
    return this.windows[d].tabs.find((t) => t.id === id);
  }
  private record(key: string) {
    if (key)
      this.history = [key, ...this.history.filter((k) => k !== key)].slice(
        0,
        50,
      );
  }
  create(d: Device, key = "", foreground = true) {
    const w = this.windows[d];
    const tab: Tab = { id: ++this.serial, stack: [entry(key)], index: 0 };
    w.tabs.push(tab);
    if (foreground || !w.selected) this.select(d, tab.id);
    return tab;
  }
  select(d: Device, id: number) {
    const tab = this.tab(d, id);
    if (!tab) return;
    this.windows[d].selected = id;
    this.record(current(tab).key);
  }
  visit(d: Device, key: string) {
    const tab = this.active(d);
    if (current(tab).key === key) return;
    tab.stack.splice(tab.index + 1);
    if (current(tab).key) tab.index++;
    tab.stack[tab.index] = entry(key);
    this.record(key);
  }
  move(d: Device, delta: number) {
    const tab = this.active(d);
    if (!tab.stack[tab.index + delta]) return;
    tab.index += delta;
    this.record(current(tab).key);
  }
  close(d: Device, id: number) {
    const w = this.windows[d],
      i = w.tabs.findIndex((t) => t.id === id);
    if (i < 0) return;
    const [tab] = w.tabs.splice(i, 1);
    if (!tab.pin && current(tab).key)
      w.closed = [tab, ...w.closed].slice(0, 10);
    if (w.selected !== id) return;
    const next = w.tabs[i] ?? w.tabs[i - 1];
    if (next) this.select(d, next.id);
    else this.create(d);
  }
  reopen(d: Device) {
    const w = this.windows[d],
      tab = w.closed.shift();
    if (!tab) return;
    if (!current(this.active(d)).key)
      w.tabs = w.tabs.filter((t) => t.id !== w.selected);
    w.tabs.push(tab);
    this.select(d, tab.id);
  }
  // A shared pin is a home address. Each window gets its own navigation history.
  openPin(d: Device, key: string) {
    if (!this.pins.some((p) => p.key === key)) return;
    const existing = this.windows[d].tabs.find((tab) => tab.pin === key);
    if (existing) {
      this.select(d, existing.id);
      return;
    }
    const tab = current(this.active(d)).key
      ? this.create(d, key)
      : this.active(d);
    if (!current(tab).key) this.visit(d, key);
    tab.pin = key;
  }
  pin(d: Device, id: number, kind: Pin["kind"]) {
    const tab = this.tab(d, id);
    if (!tab) return;
    const key = tab.pin ?? current(tab).key;
    if (!key) return;
    const existing = this.pins.find((p) => p.key === key);
    if (existing) existing.kind = kind;
    else this.pins.push({ key, kind });
    const holder = this.windows[d].tabs.find((t) => t.pin === key);
    if (holder && holder !== tab) delete holder.pin;
    tab.pin = key;
  }
  movePin(key: string, destination: string) {
    const from = this.pins.findIndex((p) => p.key === key);
    const to = this.pins.findIndex((p) => p.key === destination);
    if (from < 0 || to < 0 || from === to) return;
    this.pins[from].kind = this.pins[to].kind;
    this.pins.splice(to, 0, ...this.pins.splice(from, 1));
  }
  unpin(key: string) {
    this.pins = this.pins.filter((p) => p.key !== key);
    for (const w of Object.values(this.windows))
      for (const t of w.tabs) if (t.pin === key) delete t.pin;
  }
  // Sending opens behind the current page. Picking a remote tab brings it forward.
  // Copy the reading state once so scrolling one screen never drags the other.
  transfer(from: Device, id: number, foreground: boolean) {
    const source = this.tab(from, id);
    if (!source) return;
    const snapshot = current(source);
    if (!snapshot.key) return;
    const dest = other(from),
      w = this.windows[dest];
    let tab = w.tabs.find((t) => current(t).key === snapshot.key);
    if (!tab) {
      if (foreground && !current(this.active(dest)).key)
        tab = this.active(dest);
      else tab = this.create(dest, snapshot.key, foreground);
    }
    // Reuse the shared tile for a pin opened on the other device.
    if (source.pin && !tab.pin && !w.tabs.some((t) => t.pin === source.pin))
      tab.pin = source.pin;
    tab.stack[tab.index] = { ...snapshot };
    if (foreground) this.select(dest, tab.id);
    return tab;
  }
}
