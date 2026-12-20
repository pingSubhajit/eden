import assert from "node:assert/strict";
import test from "node:test";
import { moveItems } from "../src/components/preview/column.ts";
import { deck, sidebar, suggestions } from "../src/components/preview/views.ts";
import {
  Session,
  current,
  address,
  essays,
  site,
  matches,
} from "../src/components/preview/session.ts";

test("selecting a Mac tab keeps the sidebar rows and phone cards intact", () => {
  const s = new Session();
  const rows = sidebar(s, 242);
  const tabs = deck(s, "tabs", "");
  const remote = deck(s, "remote", "");
  s.select("mac", s.windows.mac.tabs[1].id);
  assert.deepEqual(sidebar(s, 242), rows);
  assert.equal(deck(s, "tabs", ""), tabs);
  assert.equal(deck(s, "remote", ""), remote);
  s.visit("mac", "garden");
  assert.notDeepEqual(sidebar(s, 242), rows);
  assert.notEqual(deck(s, "remote", ""), remote);
  assert.equal(deck(s, "tabs", ""), tabs);
});

test("the homepage tour finds the existing tab and preserves the guide on both devices", () => {
  const s = new Session();
  const chapters = () =>
    s.windows.mac.tabs.map((t) => [t.id, t.group, current(t).key]);
  const original = chapters();
  const phone = s.active("phone");
  const field = s.windows.mac.tabs.find((t) => current(t).key === "field");
  const saturday = s.windows.mac.tabs.find((t) => current(t).key === "groups");
  const result = suggestions(s, "mac", "kingfisher", true);
  assert.ok(result.includes(`data-act="select" data-key="field" data-id="${field.id}"`));
  assert.match(result, /Switch to Tab/);

  s.select("mac", field.id);
  Object.assign(current(field), { reader: true, scroll: 0.31 });
  s.select("mac", saturday.id);
  const sent = s.transfer("mac", saturday.id, false);
  assert.equal(s.active("phone"), phone);
  s.select("phone", sent.id);
  assert.equal(current(s.active("phone")).key, "groups");
  s.transfer("mac", field.id, true);
  assert.deepEqual(current(s.active("phone")), current(field));
  assert.equal(s.active("mac"), saturday);
  assert.deepEqual(chapters(), original);
  assert.equal(s.tab("phone", phone.id), phone);
});

test("send behind, pick up in front and resume in both directions without duplicating", () => {
  const s = new Session(),
    mac = s.active("mac"),
    phone = s.active("phone");
  Object.assign(current(mac), { scroll: 0.62, reader: true });
  const count = s.windows.mac.tabs.length;
  const sent = s.transfer("mac", mac.id, false);
  assert.equal(s.active("phone"), phone);
  assert.deepEqual(current(sent), current(mac));
  assert.equal(s.transfer("mac", mac.id, true), sent);
  assert.equal(s.active("phone"), sent);
  current(sent).scroll = 0.95;
  assert.equal(current(mac).scroll, 0.62);
  assert.equal(s.transfer("phone", sent.id, true), mac);
  assert.equal(current(mac).scroll, 0.95);
  assert.equal(s.windows.mac.tabs.length, count);
  s.close("phone", sent.id);
  assert.equal(s.active("phone"), phone);
  assert.equal(s.transfer("phone", sent.id, true), undefined);
});
test("pins sync and close independently on each device", () => {
  const s = new Session(),
    tab = s.active("mac");
  s.pin("mac", tab.id, "tile");
  s.openPin("phone", "people");
  s.visit("phone", "garden");
  assert.equal(current(tab).key, "people");
  s.close("phone", s.active("phone").id);
  s.openPin("phone", "people");
  assert.equal(current(s.active("phone")).key, "people");
  s.unpin("people");
  assert.equal(tab.pin, undefined);
  assert.equal(s.active("phone").pin, undefined);
});
test("independent tab history, close, undo, and replacing a blank tab", () => {
  const s = new Session(),
    t = s.active("phone");
  current(t).scroll = 0.4;
  s.visit("phone", "carry");
  s.move("phone", -1);
  assert.equal(current(t).scroll, 0.4);
  s.visit("phone", "sync");
  s.move("phone", 1);
  assert.equal(current(t).key, "sync");
  s.close("phone", t.id);
  assert.equal(current(s.active("phone")).key, "");
  s.reopen("phone");
  assert.equal(s.active("phone"), t);
  assert.equal(s.windows.phone.tabs.length, 1);
  s.create("phone");
  s.transfer("mac", s.windows.mac.tabs[1].id, true);
  assert.equal(s.windows.phone.tabs.length, 2);
});
test("only web addresses reach the page frame", () => {
  for (const input of [
    "javascript:alert(1)",
    "data:text/html,bad",
    "http://example.org",
    "https://user:pass@example.org",
    "not a url",
    "file:///tmp/example.org",
  ])
    assert.equal(address(input), undefined);
  assert.equal(address("eden.example/journal/why-we-built-eden"), "people");
  assert.equal(address("example.org/path"), "https://example.org/path");
});
test("reordering tiles changes both pin lists without dropping a page", () => {
  const s = new Session();
  s.openPin("mac", "code");
  const code = s.pins.find((pin) => pin.key === "code");
  moveItems(s, [code], { area: "tiles", before: s.pins[0] });
  assert.equal(s.pins[0].key, "code");
  assert.equal(s.active("mac").pin, "code");
  s.openPin("phone", s.pins[0].key);
  assert.equal(current(s.active("phone")).key, "code");
  moveItems(s, [code], {
    area: "kept",
    before: s.pins.find((p) => p.key === "drive"),
  });
  assert.equal(s.pins.find((p) => p.key === "code").kind, "row");
  assert.equal(s.pins.length, 8);
});

test("opening a sent pin uses one tile, and removing the pin keeps both tabs", () => {
  const s = new Session();
  s.openPin("mac", "mail");
  const sent = s.transfer("mac", s.active("mac").id, false);
  s.openPin("phone", "mail");
  assert.equal(s.active("phone"), sent);
  assert.equal(s.windows.phone.tabs.length, 2);
  s.unpin("mail");
  assert.equal(current(sent).key, "mail");
  assert.equal(s.active("mac").pin, undefined);
});

test("reading in order uses the existing Mac tabs and opens the pinned afterword", () => {
  const s = new Session();
  const original = s.windows.mac.tabs.map((t) => current(t).key);
  assert.deepEqual(original, essays.slice(0, -1));
  for (const key of essays) {
    assert.equal(address(site(key).url), key);
    s.read("mac", key);
    assert.equal(current(s.active("mac")).key, key);
    current(s.active("mac")).scroll = 1;
  }
  assert.equal(s.active("mac").pin, "garden");
  s.read("mac", "people");
  assert.equal(current(s.active("mac")).scroll, 0);
  assert.deepEqual(
    s.windows.mac.tabs.map((t) => current(t).key),
    essays,
  );
  assert.deepEqual(
    essays.filter((k) => matches(k, "reading")),
    ["reader", "blocker", "history"],
  );
});

test("a closed page is reachable and phone page turns keep Back working", () => {
  const s = new Session();
  const closed = s.windows.mac.tabs[1];
  s.close("mac", closed.id);
  s.read("mac", current(closed).key);
  assert.equal(current(s.active("mac")).key, "column");
  const phone = s.active("phone");
  current(phone).scroll = 0.6;
  s.read("phone", "sync");
  assert.equal(current(phone).key, "sync");
  s.move("phone", -1);
  assert.equal(current(phone).key, "commute");
  assert.equal(current(phone).scroll, 0.6);
  assert.equal(s.windows.phone.tabs.length, 1);
});
