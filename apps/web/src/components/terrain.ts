import { shore, waterLevel } from "./river.ts";
// Distances are in metres. The river runs along +Z, with the eye above the water.
type Point = [number, number, number];
const { sin, cos, PI } = Math;
export function forest() {
  let seed = 17;
  const random = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  const vertices: number[] = [];
  function triangle(
    a: Point,
    b: Point,
    c: Point,
    color: number,
    light: number,
  ) {
    const r = ((color >> 16) * light) / 255,
      g = (((color >> 8) & 255) * light) / 255,
      bv = ((color & 255) * light) / 255;
    vertices.push(
      a[0],
      a[1],
      a[2],
      r,
      g,
      bv,
      b[0],
      b[1],
      b[2],
      r,
      g,
      bv,
      c[0],
      c[1],
      c[2],
      r,
      g,
      bv,
    );
  }
  function quad(
    a: Point,
    b: Point,
    c: Point,
    d: Point,
    color: number,
    light: number,
  ) {
    triangle(a, b, c, color, light);
    triangle(a, c, d, color, light);
  }
  function limb(
    a: Point,
    b: Point,
    r: number,
    end: number,
    color: number,
    trunk = false,
  ) {
    const angle = trunk ? 0 : Math.atan2(b[0] - a[0], b[1] - a[1]);
    const ring = (v: Point, size: number, i: number): Point => {
      const t = (i * PI) / 5,
        offset = cos(t) * size;
      return [
        v[0] + cos(angle) * offset,
        v[1] - sin(angle) * offset,
        v[2] + sin(t) * size,
      ];
    };
    for (let i = 0; i < 10; i++)
      quad(
        ring(a, r, i),
        ring(a, r, i + 1),
        ring(b, end, i + 1),
        ring(b, end, i),
        color,
        0.82 + 0.23 * cos((i * PI) / 5),
      );
  }
  // Curved, folded blades. Each half slopes down from the central rib.
  function leaf(
    [x, y, z]: Point,
    angle: number,
    size: number,
    rise: number,
    width: number,
    color: number,
  ) {
    const u = cos(angle),
      v = sin(angle),
      bend = random() - 0.5;
    const point = (i: number, side: number): Point => {
      const t = i / 10;
      const reach = size * (0.56 * t + 0.44 * t * t);
      const span = width * Math.pow(sin(PI * t), 0.76) * (1 - 0.27 * t);
      const offset = span * side + bend * t * t * size * 0.5;
      return [
        x + reach * u - offset * v,
        y +
          size * (rise * t + 0.36 * sin(PI * t)) -
          0.48 * span * Math.abs(side),
        z + reach * v + offset * u,
      ];
    };
    for (let i = 0; i < 10; i++) {
      for (const side of [-1, 1]) {
        quad(
          point(i, 0),
          point(i, side),
          point(i + 1, side),
          point(i + 1, 0),
          color,
          side < 0 ? 0.76 : 1,
        );
      }
    }
  }
  const greens = [0x185441, 0x236344, 0x397d49, 0x60913e, 0x195837, 0x31744c];
  function plant(base: Point, size: number, count: number) {
    for (let j = 0; j < count; j++)
      leaf(
        base,
        j * 2.4 + random() * 0.7,
        size * (0.6 + random() * 0.55),
        random() * 1.65 - 0.47,
        size * 0.23,
        greens[Math.floor(random() * greens.length)],
      );
  }
  // Each cross section runs from the waterline to the forest floor.
  // Adjacent sections share vertices, including the edges of the water.
  function terrain(side: number, z: number): Point[] {
    const x = shore(side, z);
    return [
      [x, waterLevel, z],
      [x + side * 0.23, -1.92 + 0.08 * sin(z * 3), z],
      [x + side * 0.83, -1.7 + 0.09 * sin(z * 2.4), z],
      [x + side * 3, -1.44 + 0.17 * cos(z), z],
      [x + side * 9, 0.85 + sin(0.6 * z + side), z],
      [x + side * 38, 8 + 3 * cos(0.55 * z), z],
    ];
  }
  const start = -4,
    end = 44,
    step = 0.4;
  for (const side of [-1, 1]) {
    let row = terrain(side, start);
    for (let i = 1; i <= (end - start) / step; i++) {
      const next = terrain(side, start + i * step);
      const colors = [0x133e36, 0x22553d, 0x306846, 0x20553b, 0x144733];
      for (let j = 0; j < colors.length; j++) {
        const light = 0.98 + 0.035 * sin(i * 0.56 + j + side);
        triangle(row[j], row[j + 1], next[j], colors[j], light);
        triangle(next[j], row[j + 1], next[j + 1], colors[j], light * 0.98);
      }
      row = next;
    }
  }
  // Stagger the ledges and leave a notch for the cascade.
  function rock(
    x: number,
    y: number,
    z: number,
    w: number,
    h: number,
    d: number,
    color: number,
  ) {
    const rim = (i: number, top: boolean): Point => {
      const a = (i * PI) / 4,
        rad = top ? 0.68 : 1;
      return [
        x + cos(a) * w * rad,
        y + (top ? h * (0.84 + 0.12 * sin(a + x)) : 0),
        z + sin(a) * d * rad,
      ];
    };
    for (let i = 0; i < 8; i++) {
      quad(
        rim(i, false),
        rim(i, true),
        rim(i + 1, true),
        rim(i + 1, false),
        color,
        0.84 + 0.18 * cos(i * 0.79),
      );
      triangle(rim(i, true), [x, y + h, z], rim(i + 1, true), color, 1.22);
    }
  }
  // The passes sit at different depths, so their silhouettes change as we turn.
  for (const [depth, base, tint] of [
    [108, 25, 0xa6bf92],
    [79, 14, 0x608e72],
    [58, 7, 0x457760],
  ]) {
    const ridge = (i: number, j: number): Point => {
      const x = i * 3.1 + sin(i * 0.69 + depth);
      const h =
        base *
        (1 +
          0.36 * sin(x * 0.082 + depth) +
          0.21 * cos(x * 0.175 - depth) +
          0.09 * sin(i * 1.74));
      return [
        x + j * sin(i + depth),
        h * (1 - j / 3) + j * 0.38 * cos(i * 1.3) - j * 0.4,
        depth + 4 * cos(i * 0.48) - j * 4.8,
      ];
    };
    for (let i = -59; i < 59; i++) {
      for (let j = 0; j < 3; j++) {
        const light =
          0.97 + 0.09 * sin(i * 0.55 + depth) + 0.03 * sin(i * 1.71);
        triangle(ridge(i, j), ridge(i + 1, j), ridge(i, j + 1), tint, light);
        triangle(
          ridge(i + 1, j),
          ridge(i + 1, j + 1),
          ridge(i, j + 1),
          tint,
          light * 0.95,
        );
      }
    }
  }
  const ledgeHeight = (x: number) =>
    Math.abs(x - 5.3) < 2.15
      ? 3.9
      : 3.6 + 1.31 * cos(x * 0.63) + 0.73 * sin(x * 1.63);
  for (let i = -16; i < 16; i++) {
    const x = i * 1.65;
    rock(
      x,
      waterLevel - 0.3,
      end + 1.68,
      2.69,
      ledgeHeight(x) - waterLevel + 0.3,
      2.15,
      0x327059,
    );
    if (Math.abs(x - 5.3) > 2.1) {
      rock(x, waterLevel - 0.22, end - 1, 1.99, 2.72 + sin(i), 1.8, 0x2c6650);
      rock(
        x,
        waterLevel - 0.25,
        end - 2.4,
        1.55,
        1.1 + 0.56 * cos(i),
        1.2,
        0x1d5745,
      );
    }
  }
  // The water clears the lip horizontally and accelerates down to the pool.
  const fallsStart = vertices.length / 6;
  for (let i = 0; i < 18; i++) {
    const x = 3.81 + i * 0.16;
    const point = (t: number, u: number): Point => [
      x + u + (x - 5.26) * 0.28 * t * t,
      3.75 + (waterLevel - 3.75) * t * t,
      end + 0.86 - 2.87 * t,
    ];
    for (let j = 0; j < 8; j++) {
      const a = j / 8,
        b = (j + 1) / 8;
      quad(
        point(a, 0),
        point(a, 0.165),
        point(b, 0.165 * (1 + 0.28 * b * b)),
        point(b, 0),
        0xd9f7e6,
        1 + 0.09 * sin(i * 2.82),
      );
    }
  }
  const treesStart = vertices.length / 6;
  function tree(x: number, z: number, r: number) {
    let base: Point = [x, -2.5, z];
    const lean = (random() - 0.5) * (r > 1.8 ? 0.14 : 1);
    for (let i = 0; i < 5; i++) {
      const next: Point = [
        x + lean * i + 0.24 * sin(i * 1.9),
        i * 2.6 - 0.5,
        z + 0.32 * sin(i * 2),
      ];
      limb(
        base,
        next,
        r * (i ? 1 - 0.115 * (i - 1) : 1.45),
        r * (1 - 0.115 * i),
        0x164436,
        true,
      );
      if (i === 2 || i === 3) {
        const tip: Point = [
          next[0] - Math.sign(x - shore(-1, z)) * 2.7,
          next[1] + 1.3,
          z - 0.7,
        ];
        limb(next, tip, r * 0.62, 0.13, 0x153e30);
        plant(tip, 3.4, 9);
        for (let j = 0; j < 2; j++) {
          const start: Point = [tip[0] + j * 0.34, tip[1] + 0.35, z - 0.7];
          const end: Point = [
            start[0] + 0.14,
            start[1] - 1.7 - random() * 2.6,
            start[2],
          ];
          limb(start, end, 0.032, 0.012, 0x24523b);
          for (let k = 1; k < 8; k++)
            leaf(
              [
                start[0] + (0.14 * k) / 8,
                start[1] + ((end[1] - start[1]) * k) / 8,
                start[2],
              ],
              k * PI,
              0.28,
              -1.4,
              0.13,
              0x43814b,
            );
        }
      }
      base = next;
    }
    for (let i = 0; i < 5; i++) {
      const a = (i * 2 * PI) / 5;
      const foot: Point = [x + cos(a) * r * 1.18, -1.77, z + sin(a) * r * 1.18];
      limb(foot, [x, -0.45, z], r * 0.49, r * 0.24, 0x123b30);
      plant(foot, 1.7, 5);
    }
  }
  const flowers: Point[] = [];
  for (const side of [-1, 1]) {
    for (let i = 0; i < 14; i++) {
      const z = 1 + i * 2.91 + random();
      const r = 0.46 + random() * 0.54;
      const x = shore(side, z) + side * (r * 1.4 + 0.6 + random() * 1.6);
      tree(x, z, r);
      const edge = shore(side, z) + side * 0.77;
      plant([edge, -1.79, z], 1.76, 10);
      if (i % 3 === 1) flowers.push([edge, -1.83, z]);
    }
  }
  tree(shore(1, 7.8) + 1.38, 7.8, 0.85);
  tree(shore(-1, 17.7) - 2.64, 17.7, 2.32);
  for (const [x, , z] of flowers) {
    limb([x, -1.83, z], [x, -0.31, z], 0.028, 0.017, 0x708434);
    for (let j = 0; j < 6; j++)
      leaf(
        [x, -1.12 + j * 0.15, z],
        PI * j,
        0.27,
        1.14,
        0.103,
        j % 2 ? 0xffb538 : 0xf17231,
      );
  }
  for (let i = -15; i < 16; i++) {
    const x = i * 1.65;
    if (Math.abs(x - 5.3) < 2.1) continue;
    const ledge = ledgeHeight(x);
    plant([x, ledge - 0.31, end + 1.68], 1.4 + random() * 1.3, 8);
    plant([x, waterLevel + 2.24 + sin(i), end - 1], 1.28, 9);
  }
  for (let i = 0; i < 18; i++) {
    rock(
      3.06 + i * 0.26,
      waterLevel - 0.08,
      end - 2.03 + sin(i) * 0.22,
      0.51,
      0.25 + random() * 0.42,
      0.58,
      0xc1e5d0,
    );
  }
  // Break up the exposed slopes with clusters rooted above the high-water line.
  for (const side of [-1, 1]) {
    for (let i = 0; i < 23; i++) {
      const z = 1 + i * 1.25 + random();
      const edge = shore(side, z);
      plant(
        [edge + side * (1.5 + random()), -1.75, z],
        0.85 + random() * 1.25,
        8,
      );
      if (i % 3 === 0)
        rock(
          edge + side * 0.5,
          waterLevel - 0.16,
          z,
          0.73,
          0.62,
          0.91,
          0x275843,
        );
    }
  }
  // Fronds rooted beside the entrance and the last bend pass close to the lens.
  function frond(
    base: Point,
    side: number,
    span: number,
    drop: number,
    depth: number,
    color: number,
  ) {
    // Use the two quadratic outlines of the illustrated palm. The rows
    // sweep to opposite sides in depth, with the near row hanging lower.
    const unit = span / 350;
    const stem = (t: number): Point => [
      base[0] + side * span * t,
      base[1] + unit * 130 * t * (1 - t) - drop * t * t,
      base[2] + t * depth,
    ];
    for (let i = 0; i < 25; i++) {
      const t = i / 25,
        next = (i + 1) / 25;
      const root = stem(t);
      limb(
        root,
        stem(next),
        unit * (3.2 - 3 * t),
        unit * (3.2 - 3 * next),
        color,
      );
      if (i === 0 || i === 24) continue;
      const reach = (0.5 + 0.65 * sin(PI * t)) * (1 - 0.55 * t);
      for (const row of [-1, 1]) {
        const tip: Point = [
          root[0] + side * unit * reach * (42 + 85 * t),
          root[1] - unit * reach * (row > 0 ? 155 : -54 + 85 * t),
          root[2] - row * unit * reach * 53,
        ];
        const edge = (u: number, outer: boolean): Point => {
          const start = outer ? stem(t + 11 / 350) : root;
          const a = (1 - u) ** 2,
            b = 2 * u * (1 - u),
            c = u * u;
          return [
            a * start[0] +
              b * (root[0] + side * unit * (outer ? 44 : 38)) +
              c * tip[0],
            a * start[1] +
              b * (root[1] - row * unit * (outer ? 42 : 60)) +
              c * tip[1],
            a * start[2] + b * (root[2] - row * unit * 34 - 0.04) + c * tip[2],
          ];
        };
        let left = root,
          right = edge(0, true);
        for (let j = 1; j <= 9; j++) {
          const l = edge(j / 9, false),
            r = edge(j / 9, true);
          quad(left, right, r, l, color, (row > 0 ? 1 : 0.84) - 0.008 * j);
          left = l;
          right = r;
        }
      }
    }
  }
  for (const side of [-1, 1]) {
    const entry: Point = [side * 2.74, 1.52, 3.67];
    limb([side * 4.9, -1.95, 4.34], entry, 0.31, 0.14, 0x143d35);
    frond(entry, -side, 2.56, 1.34, -0.84, 0x124334);
    frond([side * 2.65, -1.62, 1.45], -side, 2.13, -0.9, -0.36, 0x0a3c33);
    plant([side * 2.65, -1.72, 1.45], 1.98, 9);
    const crown: Point = [side * 3.49, side > 0 ? 1.98 : 2.07, 28.55];
    limb([side * 4.8, -2.27, 28.64], crown, 0.52, 0.19, 0x174737);
    frond(
      crown,
      -side,
      side > 0 ? 1.85 : 1.57,
      side > 0 ? 1.22 : 1.05,
      -0.46,
      0x0b4135,
    );
    frond(crown, -side, side > 0 ? 2.1 : 2.32, 0.34, 0.01, 0x155940);
    frond(crown, -side, side > 0 ? 2.71 : 2.65, 0.11, 0.47, 0x29734c);
    const bank: Point = [side * 3.01, -1.8, 28.48];
    frond(bank, -side, side > 0 ? 2.56 : 2.87, -0.19, -0.44, 0x0d4235);
    frond(bank, -side, side > 0 ? 1.77 : 1.87, -0.59, -0.27, 0x155541);
    limb([side * 3.45, -2.22, 28.6], bank, 0.12, 0.05, 0x164634);
    plant([side * 3.87, -1.67, 28.44], 1.27, 10);
    frond([side * 3.33, -1.58, 28.55], -side, 1.38, -0.81, -0.29, 0x11503b);
  }
  for (const side of [-1, 1]) {
    // Understorey on the outer slopes, beyond the stream-side plants.
    for (let i = 0; i < 24; i++) {
      const z = i * 1.48 + 1;
      const x = shore(side, z) + side * (3.7 + random() * 3);
      plant([x, -1.65, z], 2.7, 6);
    }
    const branch: Point = [side * 3.08, 2.28, 5.9];
    limb([side * 5.62, -1.88, 6.39], branch, 0.4, 0.09, 0x123d32);
    frond(branch, -side, 2.96, 1.42, -1.18, 0x205a3b);
    frond(branch, -side, 2.48, 1.93, -0.38, 0x17462f);
  }
  // A folded blade with a raised midrib, pleats and small splits along its edge.
  // The stalks meet the banks at the pivots used in the vertex shader.
  function broadLeaf(
    side: number,
    baseY: number,
    tipY: number,
    reach: number,
    depth: number,
    width: number,
    color: number,
  ) {
    const slope = tipY - baseY;
    const point = (t: number, lane: number): Point => {
      const span = width * Math.sin(PI * t) ** 0.69 * (1.18 - 0.38 * t);
      const across = lane * span;
      const curve = sin(PI * t);
      return [
        side * (2.8 - reach * t + (across * slope) / 4),
        baseY + slope * t + 0.32 * curve + across,
        0.45 +
          (depth - 0.45) * t -
          0.23 * curve +
          0.27 * Math.abs(across) +
          0.008 * across * sin(62 * t),
      ];
    };
    const rim = (i: number, sign: number) => {
      const notch = i === 23 || i === 32 || i === 39;
      return point(i / 48, sign * (notch ? 0.54 : 1));
    };
    for (let i = 0; i < 48; i++) {
      const t = i / 48,
        u = (i + 1) / 48;
      for (const sign of [-1, 1]) {
        const a = point(t, 0),
          b = point(u, 0);
        const light = (sign > 0 ? 0.74 : 1) * (0.985 + 0.018 * sin(i * 1.4));
        quad(a, rim(i, sign), rim(i + 1, sign), b, color, light);
        if (i % 4 === 0) {
          const vein = (t: number, lane: number): Point => {
            const v = point(t, lane);
            v[2] -= 0.016;
            return v;
          };
          triangle(
            vein(t, 0),
            vein(t + 0.059, sign * 0.87),
            vein(t + 0.004, 0),
            0x87b678,
            0.74,
          );
        }
      }
      limb(
        point(t, 0),
        point(u, 0),
        0.015 * (1 - t),
        0.015 * (1 - u),
        0x87ac65,
      );
    }
  }
  const entrance: number[] = [];
  for (const side of [-1, 1]) {
    entrance.push(vertices.length / 6);
    const shift = side * 0.12;
    limb(
      [2.8 * side, -2.22, 0.45],
      [2.8 * side, 2.48, 0.45],
      0.26,
      0.12,
      0x133b2c,
    );
    broadLeaf(side, -1.81, 0.62 + shift, 3.31, 2.4 + shift, 0.86, 0x367950);
    broadLeaf(side, 1.96, -0.23 - shift, 3.26, 2.16 - shift, 0.97, 0x205f41);
    broadLeaf(side, 1.27, 1.66, 3.42, 1.98, 0.86, 0x438046);
    broadLeaf(side, -1.87, -1.22, 3.62, 1.94, 0.9, 0x104332);
    broadLeaf(side, 1.44, -0.92 + shift, 2.99, 1.79 + shift, 0.61, 0x1b553c);
    broadLeaf(
      side,
      -1.24,
      0.37 - shift,
      3.04,
      1.48 - shift,
      0.66,
      side < 0 ? 0x336f42 : 0x215e49,
    );
    frond([side * 2.8, 0.84, 0.45], -side, 2.33, 0.83 - shift, 0.54, 0x0b3e33);
    frond(
      [side * 2.8, -1.45, 0.45],
      -side,
      2.51,
      -0.76 + shift,
      0.54,
      0x103b2e,
    );
  }
  const waterStart = vertices.length / 6;
  // The second attribute on water vertices stores distance from the shore.
  function section(z: number) {
    const a = shore(-1, z),
      b = shore(1, z);
    return [a, a + 0.25, a + 0.9, (a + b) / 2, b - 0.9, b - 0.25, b].map(
      (x) => [x, waterLevel, z, Math.min(x - a, b - x), 0, 0],
    );
  }
  let row = section(start);
  for (let i = 1; i <= (end - start) / step; i++) {
    const next = section(start + i * step);
    for (let j = 0; j < row.length - 1; j++) {
      vertices.push(
        ...row[j],
        ...row[j + 1],
        ...next[j],
        ...next[j],
        ...row[j + 1],
        ...next[j + 1],
      );
    }
    row = next;
  }
  return {
    data: new Float32Array(vertices),
    fallsStart,
    treesStart,
    entrance,
    waterStart,
  };
}
