// The sidebar and page turns all follow this order. Keep the prose
// in the Astro templates so it doesn't ship a second time in the script.
export const journal = "https://eden.example/journal/";

const titles = {
  people: ["Why we built Eden", "why-we-built-eden"],
  column: ["A column of tabs", "a-column-of-tabs"],
  field: ["One field, three uses", "the-address-field"],
  pins: ["What to pin", "pins-and-folders"],
  groups: ["A group for Saturday", "tab-groups"],
  spaces: ["Spaces and profiles", "spaces-and-profiles"],
  reader: ["Reading a long page", "reading-mode-and-split-view"],
  blocker: ["Quieter pages", "quieter-pages"],
  history: ["Finding a lost page", "history-and-downloads"],
  commute: ["Eden on the train", "the-walk-home"],
  sync: ["Tabs that follow you", "tabs-that-follow-you"],
  carry: ["Where you left off", "where-you-left-off"],
  private: ["A private tab", "private-tabs"],
  privacy: ["What leaves your Mac", "no-account-to-make"],
  garden: ["Why we called it Eden", "why-eden"],
} as const;
export type ArticleKey = keyof typeof titles;

export interface Chapter {
  name: string;
  colour: string;
  keys: readonly ArticleKey[];
}

export const chapters: readonly Chapter[] = [
  { name: "First steps", colour: "sage", keys: ["column", "field"] },
  {
    name: "Keeping order",
    colour: "ochre",
    keys: ["pins", "groups", "spaces"],
  },
  { name: "Reading", colour: "rose", keys: ["reader", "blocker", "history"] },
  { name: "Across devices", colour: "sky", keys: ["commute", "sync", "carry"] },
  { name: "Privacy", colour: "heather", keys: ["private", "privacy"] },
];

function article(key: ArticleKey, section: string) {
  const [title, slug] = titles[key];
  return { key, title, slug, section };
}

export const articles = [
  article("people", "Foreword"),
  ...chapters.flatMap(({ name, keys }, i) =>
    keys.map((key) => article(key, `Chapter ${i + 1} · ${name}`)),
  ),
  article("garden", "Afterword"),
];
