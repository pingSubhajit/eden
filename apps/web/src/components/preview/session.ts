import { articles, chapters, journal } from "../articles.ts";

export type Device = "mac" | "phone";
export const other = (device: Device) => (device === "mac" ? "phone" : "mac");
export const names = { mac: "Mac", phone: "iPhone" };
export const essays: readonly string[] = articles.map((article) => article.key);
export const tiles = ["mail", "calendar", "video", "code", "chat", "store"];
type Site = { title: string; url: string; icon: string; keywords?: string };
const catalog = new Map<string, Site>();
for (const article of articles) {
  catalog.set(article.key, {
    title: article.title,
    keywords:
      article.key === "field" ? article.section + " kingfisher" : article.section,
    icon:
      article.key === "garden" || article.key === "commute"
        ? article.key
        : "journal",
    url: journal + article.slug,
  });
}
for (const [key, title, url] of [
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
export type Tab = {
  id: number;
  stack: Entry[];
  index: number;
  pin?: string;
  group?: number;
  name?: string;
};
export type Pin = {
  key: string;
  kind: "tile" | "row";
  group?: number;
  name?: string;
};
export type Group = {
  id: number;
  name: string;
  kept: boolean;
  open: boolean;
  position: number;
  colour: string;
};
export const current = (tab: Tab) => tab.stack[tab.index];
const entry = (key: string): Entry => ({ key, scroll: 0, reader: false });
export const loose = (t: Tab) => !t.pin && !t.group;
type Closed = { saved: { tab: Tab; index: number }[]; front: number };
type WindowState = { tabs: Tab[]; selected: number; closed: Closed[] };
const windowState = (): WindowState => ({ tabs: [], selected: 0, closed: [] });

export class Session {
  windows = { mac: windowState(), phone: windowState() };
  pins: Pin[] = [
    ...tiles.map((key) => ({ key, kind: "tile" as const })),
    { key: "garden", kind: "row", group: 1 },
    { key: "drive", kind: "row" },
  ];
  groups: Group[] = [
    {
      id: 1,
      name: "Worth keeping",
      kept: true,
      open: false,
      position: 0,
      colour: "stone",
    },
  ];
  remoteOpen = false;
  nextGroup = 2;
  history: string[] = [];
  private serial = 0;
  constructor() {
    this.create("mac", "people");
    chapters.forEach(({ name, colour, keys }, i) => {
      const id = this.nextGroup++;
      this.groups.push({
        id,
        name: `${i + 1}. ${name}`,
        colour,
        open: i === 0,
        position: i + 1,
        kept: false,
      });
      for (const key of keys) this.create("mac", key, false).group = id;
    });
    this.create("phone", "commute");
  }
  // Turning a page in the book should leave the chapter tabs in place.
  // On the phone the book travels in one tab, with Back to retrace it.
  read(d: Device, key: string) {
    if (d === "phone") {
      this.visit(d, key);
      return;
    }
    const open = this.windows.mac.tabs.find((t) => current(t).key === key);
    if (open) {
      current(open).scroll = 0;
      this.select(d, open.id);
    } else if (this.pins.some((p) => p.key === key)) {
      this.openPin(d, key);
      this.visit(d, key);
    } else this.create(d, key);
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
    this.closeTabs(d, (t) => t.id === id);
  }
  clearTabs() {
    this.closeTabs("mac", loose);
  }
  // Clear is a single undo step. Keep the slots so that reopening it
  // restores the loose tabs on either side of a group.
  private closeTabs(d: Device, shouldClose: (t: Tab) => boolean) {
    const w = this.windows[d];
    const saved: Closed["saved"] = [];
    let next = -1,
      kept = 0;
    w.tabs = w.tabs.filter((tab, index) => {
      if (!shouldClose(tab)) {
        kept++;
        return true;
      }
      if (tab.id === w.selected) next = kept;
      if (!tab.pin && current(tab).key) saved.push({ tab, index });
      return false;
    });
    if (saved.length)
      w.closed = [{ saved, front: w.selected }, ...w.closed].slice(0, 10);
    if (next < 0) return;
    const tab = w.tabs[next] ?? w.tabs[next - 1];
    if (tab) this.select(d, tab.id);
    else this.create(d);
  }
  reopen(d: Device) {
    const w = this.windows[d],
      batch = w.closed.shift();
    if (!batch) return;
    const active = this.active(d);
    if (loose(active) && !current(active).key)
      w.tabs = w.tabs.filter((t) => t !== active);
    for (const { tab, index } of batch.saved) {
      if (!this.groups.some((g) => g.id === tab.group && !g.kept))
        delete tab.group;
      w.tabs.splice(index, 0, tab);
    }
    const front =
      batch.saved.find(({ tab }) => tab.id === batch.front) ?? batch.saved[0];
    this.select(d, front.tab.id);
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
    delete tab.group;
    tab.pin = key;
  }
  pin(d: Device, id: number, kind: Pin["kind"]) {
    const tab = this.tab(d, id);
    if (!tab) return;
    const key = tab.pin ?? current(tab).key;
    if (!key) return;
    const existing = this.pins.find((p) => p.key === key);
    if (existing) {
      existing.kind = kind;
      delete existing.group;
    } else this.pins.push({ key, kind, name: tab.name });
    const holder = this.windows[d].tabs.find((t) => t.pin === key);
    if (holder && holder !== tab) delete holder.pin;
    delete tab.group;
    tab.pin = key;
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
    if (source.pin && !tab.pin && !w.tabs.some((t) => t.pin === source.pin)) {
      delete tab.group;
      tab.pin = source.pin;
    }
    tab.stack[tab.index] = { ...snapshot };
    if (foreground) this.select(dest, tab.id);
    return tab;
  }
}
