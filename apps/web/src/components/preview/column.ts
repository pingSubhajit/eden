import {
  current,
  site,
  type Group,
  type Pin,
  type Session,
  type Tab,
} from "./session.ts";

export type Member = Tab | Pin;
export type Item = Member | Group;
export type Area = "tiles" | "kept" | "tabs";
export type Place = { area: Area; group?: Group; before?: Item };

export function itemKey(item: Item) {
  if ("kept" in item) return "group:" + item.id;
  return "key" in item ? "pin:" + item.key : "tab:" + item.id;
}

export function members(s: Session, group: Group): Member[] {
  return group.kept
    ? s.pins.filter((p) => p.group === group.id)
    : s.windows.mac.tabs.filter((t) => t.group === group.id && !t.pin);
}

// The two lists own their pages. Only the headings need a separate position
// so that an empty folder still has a place to accept the next drop.
export function columnItems(s: Session) {
  const tiles = s.pins.filter((p) => p.kind === "tile");
  function lane<T extends Member>(rows: T[], kept: boolean) {
    const groups = s.groups.filter((g) => g.kept === kept);
    const list: (T | Group)[] = [];
    for (const row of rows) {
      const group = groups.find((g) => g.id === row.group);
      if (!group) list.push(row);
      else if (!list.includes(group)) list.push(group);
    }
    // A nonempty group follows its first page even if an earlier tab
    // was closed or pinned from the other preview.
    for (const group of groups)
      if (!list.includes(group)) list.splice(group.position, 0, group);
    return list;
  }
  return {
    tiles,
    kept: lane(
      s.pins.filter((p) => p.kind === "row"),
      true,
    ),
    tabs: lane(
      s.windows.mac.tabs.filter((t) => !t.pin),
      false,
    ),
  };
}

export function groupLinks(rows: Member[]) {
  return rows
    .map((row) => ("key" in row ? row.key : current(row).key))
    .filter(Boolean)
    .map((key) => site(key).url)
    .join("\n");
}

export function canMove(s: Session, items: Item[], place: Place) {
  const { area, group, before } = place;
  if (
    !items.length ||
    new Set(items).size !== items.length ||
    (before && items.includes(before))
  )
    return false;
  if (group && (area === "tiles" || group.kept !== (area === "kept")))
    return false;
  const keys = new Set<string>();
  for (const item of items) {
    if ("kept" in item && (items.length !== 1 || group || area === "tiles"))
      return false;
    if (area === "tabs") continue;
    // A pin has one home per address. Reject the entire move if it would
    // merge two independent histories or lose a blank page.
    for (const row of "kept" in item ? members(s, item) : [item]) {
      const key = "key" in row ? row.key : current(row).key;
      if (
        !key ||
        keys.has(key) ||
        s.pins.some((p) => p.key === key && p !== row)
      )
        return false;
      keys.add(key);
    }
  }
  return true;
}

export function moveItems(s: Session, items: Item[], place: Place) {
  if (!canMove(s, items, place)) return false;
  const { tiles, kept, tabs } = columnItems(s);
  const lists: Record<Area, Item[]> = { tiles, kept, tabs };
  const children = new Map(s.groups.map((g) => [g, members(s, g)]));
  const target: Item[] | undefined = place.group
    ? children.get(place.group)
    : lists[place.area];
  if (!target || (place.before && !target.includes(place.before))) return false;
  const moving = new Set(items);
  for (const list of [...Object.values(lists), ...children.values()]) {
    for (let i = list.length - 1; i >= 0; i--)
      if (moving.delete(list[i])) list.splice(i, 1);
  }
  if (moving.size) return false;
  target.splice(
    place.before ? target.indexOf(place.before) : target.length,
    0,
    ...items,
  );
  const pins: Pin[] = [],
    open: Tab[] = [];
  const groups: Group[] = [];
  function placeRow(row: Member, area: Area, group?: Group) {
    if (area === "tabs") {
      let tab: Tab;
      if ("key" in row) {
        tab =
          s.windows.mac.tabs.find((t) => t.pin === row.key) ??
          s.create("mac", row.key, false);
        tab.name = row.name;
        s.unpin(row.key);
      } else tab = row;
      tab.group = group?.id;
      open.push(tab);
    } else {
      const kind = area === "tiles" ? "tile" : "row";
      let pin: Pin;
      if ("key" in row) pin = row;
      else {
        const key = current(row).key;
        row.pin = key;
        delete row.group;
        pin = { key, kind, name: row.name };
      }
      pin.group = group?.id;
      pin.kind = kind;
      pins.push(pin);
    }
  }
  for (const area of ["tiles", "kept", "tabs"] as const) {
    lists[area].forEach((item, position) => {
      if ("kept" in item) {
        item.kept = area === "kept";
        item.position = position;
        groups.push(item);
        for (const row of children.get(item)!) placeRow(row, area, item);
      } else placeRow(item, area);
    });
  }
  s.pins = pins;
  s.groups = groups;
  s.windows.mac.tabs = [...open, ...s.windows.mac.tabs.filter((t) => t.pin)];
  return true;
}

export function createGroup(
  s: Session,
  kept: boolean,
  contents: Member[] = [],
) {
  const list = kept ? columnItems(s).kept : columnItems(s).tabs;
  const first = list.find(
    (item) => !("kept" in item) && contents.includes(item),
  );
  const group: Group = {
    id: s.nextGroup++,
    kept,
    name: kept ? "New Folder" : "New Group",
    position: list.length,
    open: true,
    colour: "stone",
  };
  s.groups.push(group);
  const area = kept ? "kept" : "tabs";
  if (first) moveItems(s, [group], { area, before: first });
  if (contents.length) moveItems(s, contents, { area, group });
  return group;
}

export function separate(s: Session, group: Group) {
  const rows = members(s, group);
  if (rows.length)
    moveItems(s, rows, { area: group.kept ? "kept" : "tabs", before: group });
  s.groups = s.groups.filter((g) => g !== group);
  for (const g of s.groups)
    if (g.kept === group.kept && g.position > group.position) g.position--;
}

export function allItems(s: Session) {
  return new Map<string, Item>(
    [...s.pins, ...s.windows.mac.tabs.filter((t) => !t.pin), ...s.groups].map(
      (item) => [itemKey(item), item],
    ),
  );
}
