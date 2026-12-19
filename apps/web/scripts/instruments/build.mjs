// Authoring only. With the Anatomy skill installed, run node build.mjs --audit.
// The site loads the resulting SVG files and doesn't need the drawing kit.
import { writeFileSync } from "node:fs";
import * as k from "../../../../.agents/skills/anatomy/kit/iso-kit.mjs";
import * as A from "../../../../.agents/skills/anatomy/kit/audit.mjs";
import { ticket, cabinet, press } from "./machines.mjs";

const width = 600;
const height = 360;
const frames = Array.from({ length: 41 }, (_, i) => i / 40);

function draw(name, build) {
  const parts = [];
  const plan = (x, y, w, d, r = 1) => ({ x, y, w, d, r });
  const block = (name, x, y, z, w, d, h, options = {}) =>
    parts.push({
      name,
      plan: plan(x, y, w, d, options.r ?? Math.min(1, w / 4, d / 4)),
      z,
      h,
      ...options,
    });
  const drum = (name, x, y, z, radius, h, options = {}) =>
    parts.push({
      name,
      plan: plan(x - radius, y - radius, 2 * radius, 2 * radius, radius),
      z,
      h,
      radius,
      ...options,
    });
  const { azimuth, elevation } = build({ block, drum });
  const points = parts.flatMap(({ plan, z, h, move = [0, 0, 0] }) =>
    k.boxCorners(plan, z, z + h).flatMap((point) => [point, point.map((n, i) => n + move[i])]),
  );
  const P = k.fitProjection(points, width, height, { pad: 24, azimuth, elevation });
  const R = A.recorder(P);
  const at = (point) => k.iso(point, P);
  const line = (d, tone = "mid", free = false) => k.lineSvg(d, { tone, free });
  const dots = (points, size = 0.62) => k.dotsSvg(points.map(at), { size, tone: "hi" });
  const face = (x, y, z, w, h) =>
    k.pathOf(
      [
        [x, y, z],
        [x + w, y, z],
        [x + w, y, z + h],
        [x, y, z + h],
      ].map(at),
      true,
    );

  for (const part of parts) {
    const { plan: p, move, z, h, radius, tone = "mid", lit, ground } = part;
    const { x, y, w, d } = p;
    const cx = x + w / 2,
      cy = y + d / 2,
      top = z + h,
      front = y + d;
    const id = R.nameFor(part.name);
    const bevel = Math.min(0.85, h / 4, w / 6, d / 6);
    const surface = radius
      ? k.cylinder(cx, cy, radius, z, h, P, 36, bevel)
      : k.slabOf(p, z, h, P, 4, bevel);
    const shape = radius
      ? A.cylinder(cx, cy, radius, z, h, { name: id, ground })
      : A.slab(p, z, h, { name: id, ground }, 4);
    let inner = "";
    if (part.seam) inner += line(k.sideSeam(p, z + part.seam, P, 4), "lo");
    if (part.inset) inner += line(k.planOutline(k.insetPlan(p, part.inset), top, P, 4), "lo");
    if (part.screws) {
      const corners = k.corners(p, part.screws);
      inner += line(corners.map(([a, b]) => k.ring(a, b, 1.65, top, P, 14)).join(""), "mid");
      inner += dots(
        corners.map(([a, b]) => [a, b, top]),
        0.52,
      );
    }
    if (part.grip) {
      inner += line(k.knurl(cx, cy, radius, z, top, part.grip, P, 0), "lo");
      inner += line(k.ring(cx, cy, radius - 1.5, top, P), "mid");
      inner += line(k.lineOnTop([cx, cy], [cx + radius - 1.5, cy], top, P), "hi");
      inner += dots([[cx, cy, top]]);
    }
    if (part.ruler) {
      const ticks = k.topTicks(x + 4, x + w - 4, 3, 5, y, top, [2, 4], P);
      inner += line(ticks.minor, "lo") + line(ticks.major, "hi");
    }
    if (part.ribs) {
      for (let a = x + 3; a < x + w - 2; a += 2.5)
        inner += line(k.rise([a, front], z, top, P), "lo");
    }
    if (part.label) {
      inner += line(face(x + 2, front, z + 2, w - 4, h - 4), "mid");
      inner += dots([
        [x + 4, front, z + h / 2],
        [x + w - 4, front, z + h / 2],
      ]);
      for (const offset of [0, 4])
        inner += line(
          k.segment(
            [x + 8, front, z + h / 2 + 2 - offset],
            [x + w - 9 - offset, front, z + h / 2 + 2 - offset],
            P,
          ),
          "hi",
          true,
        );
    }
    if (part.print) {
      // Printed lines on a card follow the face even when the card slides.
      const { rows, across, timetable, ticket } = part.print;
      const pt = (u, v) => (across ? [x + u, y + v, top] : [x + u, front, top - v]);
      const depth = across ? d : h;
      const point = (a, b) => at(pt(a, b));
      inner += line(
        k.pathOf(
          [
            [4, 4],
            [w - 4, 4],
            [w - 4, depth - 4],
            [4, depth - 4],
          ].map(([a, b]) => point(a, b)),
          true,
        ),
        "mid",
      );
      const rule = (u, v, end, b = v) => k.pathOf([point(u, v), point(end, b)]);
      if (timetable) {
        inner += line(rule(4, 14, w - 4) + rule(27, 4, 27, depth - 4), "lo");
        inner += line(rule(9, 9, 22) + rule(32, 9, 64), "hi", true);
        const holes = [];
        for (let v = 6; v < depth - 4; v += 6) holes.push(pt(2, v), pt(w - 2, v));
        inner += dots(holes, 1);
      }
      const first = timetable ? 19 : 9;
      const last = depth - (ticket ? 28 : 9);
      for (let i = 0; i < rows; i++) {
        const v = first + (i * (last - first)) / (rows - 1);
        const end = w - [13, 8, 17, 9][i % 4];
        const row = timetable
          ? rule(9, v, 15) + rule(17, v, 22) + rule(32, v, end)
          : rule(8, v, end);
        inner += line(row, i === 0 ? "hi" : "mid", true);
      }
      if (ticket) {
        // Both impressions carry the same ticket stub.
        inner += line(rule(4, depth - 22, w - 4), "lo");
        let bars = "";
        for (let u = 9; u < w - 8; u += 2) {
          if (u % 7 !== 0) bars += rule(u, depth - 18, u, depth - 8);
          if (u % 5 === 0) bars += rule(u + 1, depth - 18, u + 1, depth - 8);
        }
        inner += line(bars, "hi", true);
      }
    }
    const svg = k.solidSvg(surface, {
      tone: lit ? "lit" : tone,
      lit,
      inner,
      crease: tone === "lo" ? "faint" : "lo",
    });
    R.put({ name: id, at: [cx, cy, z + h / 2], move, svg, shapes: [R.solid(shape)] });
  }

  // Check the whole travel. The SVG uses a single painter's order, so each
  // pair that overlaps in any pose must agree on which part is in front.
  const { items, overlaps } = A.settle(R, P, { states: frames });
  A.auditOrExit(R, P, { frames, apart: true });
  const order = A.orderKeys(
    items.map((item) => ({ key: item.key })),
    overlaps,
  );
  const sorted = items
    .map((part, i) => ({ ...part, rank: order.keys[i] }))
    .sort((a, b) => a.rank - b.rank);
  if (order.dropped.length || order.cycles.length) throw Error(name + ": no fixed painter's order");
  const base = parts.find((part) => part.name === "plinth");
  let markup = `<path class="iso-halo" d="${k.haloOf(base.plan, 0, 2, P)}"/>`;
  let travel = "";
  for (const item of sorted) {
    const vector = item.move.some(Boolean)
      ? k
          .axisVector(P, item.move)
          .map((n) => n.toFixed(2))
          .join(" ")
      : "";
    if (vector !== travel) {
      if (travel) markup += "</g>";
      if (vector) markup += `<g data-travel="${vector}">`;
      travel = vector;
    }
    markup += item.svg + "\n";
  }
  if (travel) markup += "</g>";
  const svg = `<svg class="iso-svg" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${width} ${height}" aria-hidden="true">\n${markup}</svg>\n`;
  const file = new URL(`../../src/components/preview/instruments/${name}.svg`, import.meta.url);
  if (!process.exitCode) writeFileSync(file, svg);
}

for (const [name, build] of Object.entries({ pins: ticket, spaces: cabinet, sync: press })) {
  if (!process.argv.includes("--only") || process.argv.includes(name)) draw(name, build);
}
