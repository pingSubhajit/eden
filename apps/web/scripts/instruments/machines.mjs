// Dimensions are in the same bench coordinates for all three instruments.
// The floor is z=0 and the near edge is at positive y.
function bench({ block, drum }, width, depth) {
  for (const x of [15, width - 15]) {
    for (const y of [14, depth - 14]) {
      drum("pad", x, y, 0, 8, 2, { ground: true, tone: "lo" });
      drum("foot", x, y, 2, 6, 4, { tone: "lo" });
    }
  }
  block("plinth", 0, 0, 6, width, depth, 7, { r: 8, tone: "lo", seam: 2 });
  block("trim", 2, 2, 13, width - 4, depth - 4, 2, { r: 6, screws: 5, inset: 3 });
}

export function ticket(parts) {
  const { block, drum } = parts;
  bench(parts, 262, 114);

  // The paper travels inside a hollow case. The cap is in two halves
  // so the slip really does pass through the throat in every pose.
  block("back", 13, 13, 15, 154, 6, 61);
  for (const x of [13, 161]) {
    block("rear cheek", x, 19, 15, 6, 22, 61, { seam: 9 });
    block("front cheek", x, 41, 15, 6, 53, 61, { seam: 9 });
  }
  block("door", 13, 94, 15, 154, 7, 61, { seam: 9, r: 2 });
  block("rear cover", 13, 13, 76, 154, 28, 4, { screws: 5, r: 3 });
  block("console", 13, 43, 76, 154, 58, 4, { screws: 5, inset: 3, r: 3 });
  for (const x of [19, 145]) block("end stop", x, 41, 76, 16, 2, 4);
  block("guide", 30, 36, 80, 120, 5, 4);
  block("cutter", 30, 43, 80, 120, 5, 4, { ribs: true });
  block("timetable", 36, 41, 75, 108, 2, 61, {
    move: [0, 0, -59],
    print: { rows: 6, timetable: true },
    tone: "hi",
  });
  for (const x of [34, 59, 84]) {
    block("bezel", x, 60, 80, 21, 23, 3, { r: 3 });
    block("key", x + 2, 62, 83, 17, 19, 6, { r: 2.5, inset: 2, tone: "hi" });
  }
  drum("feed collar", 132, 72, 80, 16, 3);
  drum("paper feed", 132, 72, 83, 12, 10, { tone: "hi", grip: 40 });
  block("maker plate", 32, 101, 41, 53, 2, 20, { label: true });
  for (let x = 103; x < 148; x += 6) block("vent", x, 101, 36, 2, 1, 28, { tone: "lo" });
  for (const x of [21, 159]) {
    for (const z of [31, 68]) block("fastener", x, 101, z, 3, 1, 3);
  }

  // The address is held separately, out of reach of the feed.
  block("pin board", 177, 15, 15, 72, 82, 7, { r: 4, seam: 3, screws: 5, inset: 3 });
  block("address", 186, 26, 22, 54, 60, 1, { print: { rows: 6, across: true }, tone: "hi" });
  drum("point", 213, 36, 23, 2, 11, { tone: "hi" });
  drum("pin skirt", 213, 36, 34, 12, 4, { lit: true });
  drum("pin stem", 213, 36, 38, 7, 10, { lit: true });
  drum("pin crown", 213, 36, 48, 10, 6, { lit: true, grip: 28 });
  return { azimuth: 57, elevation: 31 };
}

export function cabinet(parts) {
  const { block } = parts;
  bench(parts, 258, 126);
  block("back", 8, 8, 15, 242, 6, 70);
  for (const x of [8, 125, 242]) block("upright", x, 14, 15, 8, 104, 70, { seam: 7 });
  block("crown", 6, 6, 85, 246, 114, 6, { r: 4, inset: 4, screws: 9, seam: 2 });
  block("spine", 124, 14, 91, 10, 76, 2, { r: 2, screws: 3, inset: 1 });
  block("index", 26, 96, 91, 206, 10, 1, { ruler: true });
  for (const x of [39, 178]) {
    block("card frame", x, 26, 91, 41, 47, 1, { inset: 2 });
    block("catalogue", x + 3, 29, 92, 35, 41, 1, { print: { rows: 5, across: true } });
  }

  for (const [x, open, count] of [
    [19, true, 3],
    [136, false, 2],
  ]) {
    for (const rail of [x + 3, x + 95]) block("runner", rail, 16, 15, 5, 100, 4);
    const y = open ? 81 : 18;
    const move = [0, open ? -63 : 63, 0];
    const tray = (name, dx, dy, z, w, d, h, details) =>
      block(name, x + dx, y + dy, z, w, d, h, { move, ...details });
    tray("floor", 0, 0, 19, 103, 98, 4);
    tray("back plate", 0, 0, 23, 103, 4, 52);
    for (const side of [0, 99]) tray("drawer side", side, 4, 23, 4, 94, 24, { seam: 18 });
    tray("drawer face", -2, 98, 17, 107, 6, 66, { r: 2, seam: 5 });
    for (const corner of [4, 96]) {
      for (const z of [25, 74]) tray("rivet", corner, 104, z, 3, 1, 3);
    }
    tray("label holder", 24, 104, 53, 55, 2, 21, { label: true, tone: "hi" });
    for (const post of [21, 75]) tray("handle mount", post, 104, 35, 7, 11, 7);
    tray("handle", 19, 115, 33, 65, 7, 11, { ribs: true, tone: "hi", r: 2 });
    for (let i = 0; i < count; i++) {
      const pos = 42 + i * 19;
      tray("file", 6, pos, 23, 91, 3, 47, { print: { rows: 6 }, tone: "hi" });
      tray("tab", 10 + 29 * i, pos, 70, 25, 3, 11, { lit: i === 0 });
      tray("follower", 6, pos + 3, 23, 91, 3, 11, { tone: "lo" });
    }
  }
  return { azimuth: 60, elevation: 34 };
}

export function press(parts) {
  const { block, drum } = parts;
  bench(parts, 290, 158);
  block("copy bed", 12, 13, 15, 111, 130, 7, { r: 4, screws: 6, inset: 4, seam: 3 });
  block("original", 24, 56, 22, 87, 76, 1, {
    print: { rows: 5, across: true, ticket: true },
    tone: "hi",
  });
  block("clip", 51, 54, 23, 34, 6, 3, { ribs: true });
  for (const x of [21, 113]) block("stop", x, 55, 22, 3, 76, 3);

  // The key stays on the original side throughout the stroke.
  drum("bow", 41, 36, 22, 13, 4, { lit: true });
  drum("keyway", 36, 36, 26, 3.5, 0.6, { tone: "hi" });
  block("shaft", 54, 33, 22, 52, 6, 4, { lit: true, r: 0 });
  for (const x of [88, 99]) block("bit", x, 39, 22, 6, 8, 4, { lit: true, r: 0 });

  for (const x of [133, 256]) {
    block("socket", x, 17, 15, 22, 64, 9, { r: 3, screws: 5, seam: 3 });
    drum("lower collar", x + 11, 49, 24, 11, 6);
    drum("guide pillar", x + 11, 49, 30, 6, 58);
    drum("upper collar", x + 11, 49, 88, 10, 6);
    drum("nut", x + 11, 49, 105, 8, 5, { grip: 20 });
  }
  block("bridge", 130, 35, 94, 151, 28, 11, { r: 4, inset: 3, seam: 4 });
  drum("boss", 206, 49, 105, 16, 6);
  drum("wheel", 206, 49, 111, 23, 8, { grip: 56, tone: "hi" });
  drum("hub", 206, 49, 119, 8, 6);
  drum("screw", 206, 49, 65, 8, 29, { grip: 18 });
  block("platen", 157, 13, 54, 97, 70, 11, { inset: 3, seam: 3, screws: 6 });
  block("die", 161, 16, 23, 89, 67, 31, { seam: 7 });
  block("serial plate", 181, 83, 34, 49, 2, 15, { label: true });
  block("carrier", 157, 12, 15, 97, 136, 7, { r: 2, seam: 3 });
  for (const x of [157, 250]) block("track", x, 12, 22, 4, 136, 7);
  block("copy", 162, 13, 22, 87, 76, 1, {
    move: [0, 57, 0],
    print: { rows: 5, across: true, ticket: true },
    tone: "hi",
  });
  block("delivery lip", 161, 83, 23, 89, 6, 7, { ribs: true });
  block("alignment strip", 132, 88, 15, 18, 57, 2, { inset: 2, screws: 5 });
  for (const y of [103, 116, 129]) drum("registration pin", 141, y, 17, 4, 3);
  return { azimuth: 52, elevation: 32 };
}
