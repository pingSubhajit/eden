export interface Release {
  version: string;
  date: string;
  summary: string;
  changes: string[];
}

// CHANGELOG.md uses level-two headings for versions, then a short introduction
// and a list. A wrapped line belongs to the bullet above it.
export function parseChangelog(markdown: string): Release[] {
  const releases: Release[] = [];
  let release: Release | undefined;
  for (const line of markdown.split(/\r?\n/)) {
    if (line.startsWith("## ")) {
      const [version, date = ""] = line.slice(3).trim().split(/\s+—\s+/, 2);
      release = { version, date, summary: "", changes: [] };
      releases.push(release);
      continue;
    }
    if (!release || !line.trim()) continue;
    const text = line.trim().replace(/`([^`]+)`/g, "$1");
    if (text.startsWith("- ")) {
      release.changes.push(text.slice(2));
    } else if (release.changes.length) {
      release.changes[release.changes.length - 1] += " " + text;
    } else {
      release.summary = [release.summary, text].filter(Boolean).join(" ");
    }
  }
  if (!releases.some((item) => item.changes.length)) {
    throw new Error("No changelog entries found");
  }
  return releases;
}

// Keep the version with every row so a batch can span a release boundary.
export function changeRows(releases: Release[], version: string, search: string) {
  const query = search.trim().toLowerCase();
  return releases
    .filter((release) => !version || release.version === version)
    .flatMap((release) => release.changes
      .filter((text) => text.toLowerCase().includes(query))
      .map((text) => ({ release, text })));
}

export const batchSize = 20;

export const source = "https://raw.githubusercontent.com/pingSubhajit/eden/main/CHANGELOG.md";

export async function loadChangelog(request = fetch) {
  async function read(url: string) {
    const response = await request(url, {
      credentials: "omit",
      referrerPolicy: "no-referrer",
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) throw new Error("Could not load changelog");
    return parseChangelog(await response.text());
  }

  try {
    return { releases: await read(source), local: false };
  } catch {
    return { releases: await read("/changelog.txt"), local: true };
  }
}
