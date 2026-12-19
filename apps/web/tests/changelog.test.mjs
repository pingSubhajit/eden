import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { batchSize, changeRows, loadChangelog, parseChangelog, source } from "../src/changelog.ts";

const history = readFileSync(new URL("../../../CHANGELOG.md", import.meta.url), "utf8");

test("the full history preserves every entry and version in order", () => {
  const releases = parseChangelog(history);
  const rows = changeRows(releases, "", "");
  assert.equal(rows.length, history.match(/^- /gm).length);
  assert.deepEqual(releases.map((release) => release.version),
    [...history.matchAll(/^## (\S+)/gm)].map((match) => match[1]));
  const first = releases.find((release) => release.version === "0.1.0");
  assert.equal(first.date, "18 November 2026");
  assert.equal(first.summary, "The first version of Eden.");
  assert.match(first.changes[0], /its icon, its data folder/);
});

test("a page can span versions and a search covers entries beyond the first page", () => {
  const entries = Array.from({ length: batchSize - 1 }, (_, i) => "- Change " + i);
  const releases = parseChangelog([
    "# Changelog", "- outside the log", "## Unreleased", ...entries,
    "## 1.0 — 1 January 2027", "- Another change", "- Open a tab", "  on your `Mac`.",
  ].join("\r\n"));
  const rows = changeRows(releases, "", "");
  assert.equal(rows[batchSize - 1].release.version, "1.0");
  assert.equal(rows[batchSize].text, "Open a tab on your Mac.");
  assert.equal(changeRows(releases, "", "  TAB  ").length, 1);
  assert.equal(changeRows(releases, "Unreleased", "tab").length, 0);
  assert.equal(changeRows(releases, "1.0", "").length, 2);
});

test("request the public file once without credentials or referrer", async () => {
  const calls = [];
  const result = await loadChangelog(async (url, options) => {
    calls.push([url, options.credentials, options.referrerPolicy]);
    return new Response(history);
  });
  assert.deepEqual(calls, [[source, "omit", "no-referrer"]]);
  assert.equal(result.local, false);
});

test("fall back to the built copy on network, HTTP and format failures", async () => {
  for (const fail of [
    () => { throw new Error("offline"); },
    () => new Response(history, { status: 503 }),
    () => new Response("<html>Unexpected response</html>"),
  ]) {
    const result = await loadChangelog(async (url) => {
      if (url === source) return fail();
      assert.equal(url, "/changelog.txt");
      return new Response(history);
    });
    assert.equal(result.local, true);
    assert.deepEqual(result.releases, parseChangelog(history));
  }
  await assert.rejects(loadChangelog(async () => new Response("")));
});
