import assert from "node:assert/strict";
import test from "node:test";
import { moveItems } from "../src/components/preview/column.ts";
import { deck, sidebar } from "../src/components/preview/views.ts";
import {
  Session,
  current,
  address,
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

test("send behind, pick up in front and resume in both directions without duplicating", () => {
  const s = new Session(),
    mac = s.active("mac"),
    phone = s.active("phone");
  Object.assign(current(mac), { scroll: 0.62, reader: true });
  const sent = s.transfer("mac", mac.id, false);
  assert.equal(s.active("phone"), phone);
  assert.deepEqual(current(sent), current(mac));
  assert.equal(s.transfer("mac", mac.id, true), sent);
  assert.equal(s.active("phone"), sent);
  current(sent).scroll = 0.95;
  assert.equal(current(mac).scroll, 0.62);
  assert.equal(s.transfer("phone", sent.id, true), mac);
  assert.equal(current(mac).scroll, 0.95);
  assert.equal(s.windows.mac.tabs.length, 3);
  s.close("phone", sent.id);
  assert.equal(s.active("phone"), phone);
  assert.equal(s.transfer("phone", sent.id, true), undefined);
});
test("pins sync and close independently on each device", () => {
  const s = new Session(),
    tab = s.active("mac");
  s.pin("mac", tab.id, "tile");
  s.openPin("phone", "lake");
  s.visit("phone", "garden");
  assert.equal(current(tab).key, "lake");
  s.close("phone", s.active("phone").id);
  s.openPin("phone", "lake");
  assert.equal(current(s.active("phone")).key, "lake");
  s.unpin("lake");
  assert.equal(tab.pin, undefined);
  assert.equal(s.active("phone").pin, undefined);
});
test("independent tab history, close, undo, and replacing a blank tab", () => {
  const s = new Session(),
    t = s.active("phone");
  current(t).scroll = 0.4;
  s.visit("phone", "forest");
  s.move("phone", -1);
  assert.equal(current(t).scroll, 0.4);
  s.visit("phone", "lake");
  s.move("phone", 1);
  assert.equal(current(t).key, "lake");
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
  assert.equal(address("elsewhere.travel/lago-di-braies"), "lake");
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
