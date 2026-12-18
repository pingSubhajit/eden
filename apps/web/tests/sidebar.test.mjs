import assert from "node:assert/strict";
import test from "node:test";
import { Session, current } from "../src/components/preview/session.ts";
import {
  columnItems,
  groupLinks,
  moveItems,
  members,
  separate,
  createGroup,
} from "../src/components/preview/column.ts";
import { sidebar } from "../src/components/preview/views.ts";

test("opening either disclosure changes visibility without replacing the row descriptions", () => {
  const s = new Session();
  const initial = sidebar(s, 242);
  s.groups[0].open = true;
  s.remoteOpen = true;
  assert.deepEqual(sidebar(s, 242), initial);
  assert.match(JSON.stringify(initial), /The winter garden/);
  assert.match(JSON.stringify(initial), /A day on the coast/);
});

test("move into a folder and back between live tabs without losing reading state", () => {
  const s = new Session();
  const [one, two, three] = s.windows.mac.tabs;
  const group = s.groups[0];
  current(one).scroll = 0.72;
  assert.ok(moveItems(s, [one], { area: "kept", group }));
  assert.equal(one.pin, "lake");
  assert.equal(members(s, group).at(-1).key, "lake");
  s.openPin("phone", "lake");
  assert.ok(
    moveItems(s, [members(s, group).at(-1)], { area: "tabs", before: three }),
  );
  assert.deepEqual(s.windows.mac.tabs, [two, one, three]);
  assert.equal(s.active("mac"), one);
  assert.equal(one.pin, undefined);
  assert.equal(s.active("phone").pin, undefined);
  assert.equal(current(one).scroll, 0.72);
});

test("move a group by its heading across the divider and back without nesting it", () => {
  const s = new Session();
  const [one, two, three] = s.windows.mac.tabs;
  const folder = s.groups[0];
  const group = createGroup(s, false, [one, three]);
  assert.deepEqual(columnItems(s).tabs, [group, two]);
  assert.equal(moveItems(s, [group], { area: "kept", group: folder }), false);
  assert.ok(moveItems(s, [group], { area: "kept", before: folder }));
  assert.deepEqual(columnItems(s).kept.slice(0, 2), [group, folder]);
  assert.deepEqual(
    members(s, group).map((p) => p.key),
    ["lake", "forest"],
  );
  assert.ok(moveItems(s, [group], { area: "tabs" }));
  assert.deepEqual(columnItems(s).tabs, [two, group]);
  separate(s, group);
  assert.deepEqual(columnItems(s).tabs, [two, one, three]);
});

test("multi-row moves preserve order and never drop duplicate or blank pages", () => {
  const s = new Session();
  const [one, two, three] = s.windows.mac.tabs;
  assert.ok(moveItems(s, [one, three], { area: "tabs", before: two }));
  assert.deepEqual(columnItems(s).tabs, [one, three, two]);
  const copy = s.create("mac", "lake");
  const blank = s.create("mac");
  for (const t of [copy, blank]) {
    const before = JSON.stringify(s);
    assert.equal(moveItems(s, [one, t], { area: "tiles" }), false);
    assert.equal(JSON.stringify(s), before);
  }
});

test("inactive tiles become ordinary tabs without displacing the active tab", () => {
  const s = new Session();
  const first = s.active("mac");
  const mail = s.pins[0];
  assert.ok(moveItems(s, [mail], { area: "tabs", before: first }));
  assert.equal(current(s.windows.mac.tabs[0]).key, "mail");
  assert.equal(s.active("mac"), first);
  assert.equal(
    s.pins.some((p) => p.key === "mail"),
    false,
  );
});

test("closing an earlier tab leaves the following group in the right place", () => {
  const s = new Session();
  const [one, two, three] = s.windows.mac.tabs;
  const group = createGroup(s, false, [two]);
  s.close("mac", one.id);
  assert.deepEqual(columnItems(s).tabs, [group, three]);
  s.close("mac", two.id);
  separate(s, group);
  s.reopen("mac");
  assert.equal(s.active("mac"), two);
  assert.equal(two.group, undefined);
});

test("a held pin keeps its current page when its group moves under the line", () => {
  const s = new Session();
  s.openPin("mac", "garden");
  const tab = s.active("mac");
  s.visit("mac", "coast");
  const folder = s.groups[0];
  moveItems(s, [folder], { area: "tabs" });
  assert.equal(s.active("mac"), tab);
  assert.equal(current(tab).key, "coast");
  assert.equal(tab.group, folder.id);
  assert.equal(tab.pin, undefined);
  assert.deepEqual(members(s, folder), [tab]);
});

test("Clear leaves pins and groups alone and a single undo returns every loose tab", () => {
  const s = new Session();
  const [a, b, c] = s.windows.mac.tabs;
  const group = createGroup(s, false, [b]);
  s.openPin("mac", "mail");
  const pinned = s.active("mac");
  s.select("mac", c.id);
  s.clearTabs();
  assert.deepEqual(s.windows.mac.tabs, [b, pinned]);
  assert.deepEqual(members(s, group), [b]);
  assert.doesNotMatch(JSON.stringify(sidebar(s, 242)), /clear-tabs/);
  s.reopen("mac");
  assert.deepEqual(s.windows.mac.tabs, [a, b, c, pinned]);
  assert.equal(s.active("mac"), c);
});
test("Copy All Links keeps visual order, skips empty pages and puts one URL per line", () => {
  const s = new Session();
  const [a, b] = s.windows.mac.tabs;
  const group = createGroup(s, false, [a, b, s.create("mac")]);
  assert.deepEqual(groupLinks(members(s, group)).split("\n"), [
    "https://elsewhere.travel/lago-di-braies",
    "https://elsewhere.travel/isle-of-skye",
  ]);
});
