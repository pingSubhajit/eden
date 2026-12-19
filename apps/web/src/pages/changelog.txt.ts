import markdown from "../../../../CHANGELOG.md?raw";

// Astro builds a local copy alongside the page in case GitHub is unreachable.
export function GET() {
  return new Response(markdown, { headers: { "Content-Type": "text/plain; charset=utf-8" } });
}
