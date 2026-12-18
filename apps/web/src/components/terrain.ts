import { shore, waterLevel } from "./river.ts";
// Distances are in metres. The river runs along +Z, with the eye above the water.
type Point = [number, number, number];
const { sin, cos, PI } = Math;
export function forest() {
  let seed = 17;
  const random = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  // Neighbouring faces share samples. Material boundaries below are offsets
  // into the triangle index buffer, independent of how many vertices we reuse.
  let vertices = new Float32Array(320 * 1024 * 6);
  let indices = new Uint32Array(864 * 1024);
  let used = 0,
    count = 0;
  function vertex(
    x: number,
    y: number,
    z: number,
    r: number,
    g: number,
    b: number,
  ) {
    if (used === vertices.length) {
      const larger = new Float32Array(used * 2);
      larger.set(vertices);
      vertices = larger;
    }
    const index = used / 6;
    vertices[used++] = x;
    vertices[used++] = y;
    vertices[used++] = z;
    vertices[used++] = r;
    vertices[used++] = g;
    vertices[used++] = b;
    return index;
  }
  function triangle(a: number, b: number, c: number) {
    if (count === indices.length) {
      const larger = new Uint32Array(count * 2);
      larger.set(indices);
      indices = larger;
    }
    indices[count++] = a;
    indices[count++] = b;
    indices[count++] = c;
  }
  function face(
    a: Point,
    b: Point,
    c: Point,
    d: Point | null,
    color: number,
    light: number,
  ) {
    const r = ((color >> 16) * light) / 255,
      g = (((color >> 8) & 255) * light) / 255,
      blue = ((color & 255) * light) / 255;
    const first = vertex(...a, r, g, blue);
    const second = vertex(...b, r, g, blue);
    const third = vertex(...c, r, g, blue);
    triangle(first, second, third);
    if (d) triangle(first, third, vertex(...d, r, g, blue));
  }
  function limb(a: Point, b: Point, r: number, end: number, color: number) {
    const angle = Math.atan2(b[0] - a[0], b[1] - a[1]);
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
      face(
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
      const t = 0.5 - 0.5 * cos((PI * i) / 10);
      const reach = size * (0.8 * t + 0.2 * t * t);
      const span = width * Math.pow(sin(PI * t), 0.51) * (1.12 - 0.12 * t);
      const offset = span * side + bend * t * t * size * 0.5;
      return [
        x + reach * u - offset * v,
        y +
          size * (rise * t + 0.36 * sin(PI * t)) -
          0.35 * span * Math.abs(side),
        z + reach * v + offset * u,
      ];
    };
    for (let i = 0; i < 10; i++) {
      for (const side of [-1, 1]) {
        face(
          point(i, 0),
          point(i, side),
          point(i + 1, side),
          point(i + 1, 0),
          color,
          side < 0 ? 0.85 : 1,
        );
      }
    }
  }
  const greens = [0x2b604f, 0x46775e, 0x719664, 0x98ad66, 0x36634a, 0x60895b];
  function plant(base: Point, size: number, count: number) {
    for (let j = 0; j < count; j++)
      leaf(
        base,
        j * 2.4 + random() * 0.7,
        size * (0.6 + random() * 0.55),
        random() * 1.23 - 0.25,
        size * 0.31,
        greens[Math.floor(random() * greens.length)],
      );
  }
  // Shared samples give adjoining faces the same lighting along a curved edge.
  function surface(
    cols: number,
    rows: number,
    color: number,
    sample: (u: number, v: number) => [number, number, number, number],
  ) {
    const line = (j: number) =>
      Array.from({ length: cols + 1 }, (_, i) => {
        const [x, y, z, l] = sample(i / cols, j / rows);
        return vertex(
          x,
          y,
          z,
          ((color >> 16) * l) / 255,
          (((color >> 8) & 255) * l) / 255,
          ((color & 255) * l) / 255,
        );
      });
    let row = line(0);
    for (let j = 1; j <= rows; j++) {
      const next = line(j);
      for (let i = 0; i < cols; i++) {
        triangle(row[i], next[i], row[i + 1]);
        triangle(row[i + 1], next[i], next[i + 1]);
      }
      row = next;
    }
  }

  // The same rounded volumes form the banks, clumps of moss and tree crowns.
  function mound(
    x: number,
    y: number,
    z: number,
    w: number,
    h: number,
    d: number,
    color: number,
    segments = 10,
  ) {
    surface(segments, Math.ceil(segments / 2), color, (u, v) => {
      const a = 2 * PI * u,
        b = PI * (v - 0.5);
      const radius =
        cos(b) * (1 + 0.065 * sin(3 * a + z) + 0.035 * sin(5 * a + x));
      return [
        x + w * radius * cos(a),
        y + h * sin(b),
        z + d * radius * sin(a),
        0.85 + 0.26 * sin(b) + 0.09 * radius * cos(a),
      ];
    });
  }
  const start = -4,
    end = 44,
    step = 0.2;
  for (const side of [-1, 1]) {
    surface((end - start) / step, 12, 0x68835b, (u, v) => {
      const z = start + u * (end - start),
        offset = 3.4 * v * v;
      const rise =
        0.73 * (1 - Math.exp(-offset * 2)) + 0.11 * v * sin(z * 2 + side);
      return [
        shore(side, z) + side * offset,
        waterLevel + rise,
        z,
        0.59 + 0.49 * sin(v * PI * 0.85),
      ];
    });
    surface((end - start) / step, 5, 0x658165, (u, v) => {
      const z = start + u * (end - start);
      const lip = 0.73 * (1 - Math.exp(-3.4 * 2)) + 0.11 * sin(z * 2 + side);
      return [
        shore(side, z) + side * (3.4 + 34 * v),
        waterLevel + lip + v * (5 + 2 * sin(z * 0.27)),
        z,
        0.86 + 0.1 * v,
      ];
    });
  }
  // Rolling passes with rounded shoulders, descending into the valley.
  for (const [depth, height, color] of [
    [112, 23, 0xc59d90],
    [83, 14, 0xa38c83],
    [62, 8, 0x7d876d],
  ]) {
    surface(240, 7, color, (u, v) => {
      const x = (u - 0.5) * 360;
      const summit =
        height *
        (0.88 + 0.31 * sin(x * 0.078 + depth) + 0.12 * cos(0.13 * x - depth));
      const angle = v * PI * 0.55;
      return [
        x,
        -3 + summit * cos(angle),
        depth - 13 * sin(angle) + 3 * cos(x * 0.062),
        1.03 - 0.14 * v + 0.055 * sin(0.15 * x),
      ];
    });
  }
  for (let i = -10; i <= 10; i++) {
    const x = i * 2.45;
    const h = Math.abs(x - 5.3) < 2.5 ? 6.5 : 6.8 + 1.3 * cos(0.63 * x);
    mound(x, -2.55, 46.5, 3.6, h, 2.8, 0x73845e, 20);
    if (Math.abs(x - 5.3) > 3)
      mound(x, -2.4, 43, 2.6, 2.5 + 0.7 * cos(x), 2, 0x628054);
  }
  // Seat the source inside a rounded shelf that overlaps the hills behind it.
  mound(5.26, 2.72, end + 1.08, 2.85, 1.36, 1.12, 0x73845e, 24);
  // The water clears the lip horizontally and accelerates down to the pool.
  const fallsStart = count;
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
      face(
        point(a, 0),
        point(a, 0.165),
        point(b, 0.165 * (1 + 0.28 * b * b)),
        point(b, 0),
        0xfff2d5,
        1 + 0.09 * sin(i * 2.82),
      );
    }
  }
  const treesStart = count;
  // Sweep a tapering stem along a curved centreline. Rings follow the tangent.
  function stemPoint(
    path: (t: number) => Point,
    t: number,
    theta: number,
    span: number,
  ): Point {
    const p = path(t),
      a = path(Math.max(t - 0.01, 0)),
      b = path(Math.min(t + 0.01, 1));
    const angle = Math.atan2(b[0] - a[0], b[1] - a[1]);
    const offset = span * cos(theta);
    return [
      p[0] + offset * cos(angle),
      p[1] - offset * sin(angle),
      p[2] + span * sin(theta),
    ];
  }
  function stem(
    path: (t: number) => Point,
    radius: (t: number) => number,
    color: number,
    steps = 15,
    sides = 10,
  ) {
    surface(sides, steps, color, (u, t) => {
      const theta = 2 * PI * u;
      return [
        ...stemPoint(path, t, theta, radius(t)),
        0.88 + 0.22 * cos(theta + 0.6) + 0.07 * sin(t * PI),
      ];
    });
  }
  function crown([x, y, z]: Point, size: number, color: number) {
    mound(x, y, z, size, size * 0.64, size * 0.92, color, 12);
    for (let j = 0; j < 5; j++) {
      const a = (j * 2 * PI) / 5 + z,
        w = size * (0.47 + 0.12 * cos(4 * a + x));
      mound(
        x + 0.69 * size * cos(a),
        y + size * 0.18 * sin(3 * a),
        z + 0.62 * size * sin(a),
        w,
        w * 0.83,
        w,
        color,
        9,
      );
    }
  }
  function garland([x, y, z]: Point, length: number, phase: number) {
    const trail = (t: number): Point => [
      x + 0.17 * t * sin(5 * t + phase),
      y - t * length,
      z + 0.22 * t * cos(4 * t + phase),
    ];
    stem(trail, (t) => 0.024 - 0.02 * t, 0x527755, 10, 5);
    for (let i = 1; i <= 8; i++) {
      const [a, b, c] = trail(i / 8),
        w = 0.085 + 0.046 * sin(i * 0.7);
      mound(
        a + (i % 2 ? 1 : -1) * w * 0.65,
        b,
        c,
        w,
        w * 1.42,
        w * 0.78,
        i > 5 ? 0xffc59c : 0x96ac68,
        6,
      );
    }
  }
  for (const side of [-1, 1]) {
    for (let i = 0; i < 11; i++) {
      const z = 1 + i * 3.84 + side * 0.73;
      const x = shore(side, z) + side * (1.9 + 0.56 * sin(z));
      const r = 0.47 + 0.23 * cos(z * 0.8),
        height = 8 + 1.9 * sin(z * 0.9);
      const trunk = (t: number): Point => [
        x + side * (0.83 * sin(PI * t * 1.65) - 1.56 * t * t),
        -2.4 + height * t,
        z + 0.48 * sin(PI * t * 2),
      ];
      stem(
        trunk,
        (t) => r * (0.29 + 0.76 * (1 - t) + 1.55 * Math.exp(-t * 10)),
        0x344d40,
        18,
        12,
      );
      crown(trunk(1), 2.25, i % 4 === 1 ? 0xd89281 : 0x548262);
      for (const sign of [-1, 1]) {
        const [a, b, c] = trunk(sign < 0 ? 0.5 : 0.63);
        const reach = sign * (sign === side ? 3.2 : 2.42 + 0.46 * sin(z));
        const arm = (t: number): Point => [
          a + reach * (0.34 * t + 0.66 * t * t),
          b + 2.15 * t + 0.64 * sin(PI * t),
          c + 0.65 * t,
        ];
        stem(arm, (t) => r * (0.54 - 0.46 * t), 0x3e5747, 12, 8);
        crown(arm(1), 1.48, i % 3 === 0 ? 0xe8aa92 : 0x719560);
        if (sign !== side) {
          for (let j = 0; j < 3; j++)
            garland(
              arm(0.61 + 0.18 * j),
              1.24 + 0.9 * (1 + sin(z + j * 2)),
              z + j,
            );
        }
      }
    }
    for (let i = 0; i < 44; i++) {
      const z = 0.96 * i,
        x = shore(side, z);
      mound(
        x + side * 0.99,
        -1.93,
        z,
        1.16,
        0.55 + 0.23 * sin(z * 2.5),
        1.21,
        i % 2 ? 0x759457 : 0x60835b,
        12,
      );
      if (i % 2 === 0) plant([x + side * 0.95, -1.4, z], 1.27, 6);
      if (i % 3 === 1) crown([x + side * 2.15, -1.12, z], 1.23, 0x537854);
      if (i % 5 === 2) {
        // Water lilies follow the margins rather than the path of the lens.
        const pad = x - side * 0.78;
        mound(pad, waterLevel + 0.025, z, 0.55, 0.05, 0.46, 0x779650, 18);
        mound(
          pad + side * 0.5,
          waterLevel + 0.02,
          z - 0.53,
          0.32,
          0.04,
          0.36,
          0x678c60,
          14,
        );
        for (let j = 0; j < 9; j++) {
          const a = (j * 2 * PI) / 9;
          surface(6, 5, j % 2 ? 0xffb5a3 : 0xffeacb, (u, t) => {
            const curl = 0.055 + 0.25 * t;
            const spread = 0.13 * sin(PI * t) ** 0.62 * (u * 2 - 1);
            return [
              pad + curl * cos(a) - spread * sin(a),
              waterLevel +
                0.08 +
                0.22 * t * t +
                0.12 * sin(PI * t) +
                0.1 * t * cos(3 * a),
              z + curl * sin(a) + spread * cos(a),
              0.86 + 0.23 * t,
            ];
          });
        }
        mound(pad, waterLevel + 0.25, z, 0.115, 0.12, 0.115, 0xffc05e, 8);
      }
    }
  }
  // A willow on the inside of the bend screens the clearing until we round it.
  const bendX = shore(-1, 17.7) - 2.08;
  const willow = (t: number): Point => [
    bendX - 0.78 * sin(t * PI * 2) + 0.7 * t,
    -2.55 + 10 * t,
    17.7 + 0.52 * sin(t * PI),
  ];
  const willowRadius = (t: number) => 2.42 + 1.16 * Math.exp(-t * 8) - 0.98 * t;
  stem(willow, willowRadius, 0x324b3c, 30, 24);
  for (const side of [-1, 1]) {
    const [x, y, z] = willow(0.44);
    const fork = (t: number): Point => [
      x + side * 4.6 * t * t,
      y + 3.9 * t + 1.46 * sin(PI * t),
      z - 1.4 * t,
    ];
    stem(fork, (t) => 1.15 * (1 - t) + 0.14, 0x344e40, 20, 14);
    crown(fork(1), 2.65, 0x799b68);
    for (let i = 0; i < 9; i++)
      garland(fork(0.51 + i * 0.058), 2.3 + 1.25 * cos(i * 0.83), i);
  }
  crown(willow(1), 3.5, 0x618860);
  for (let i = 0; i < 6; i++) {
    const a = (i * PI) / 3;
    const root = (t: number): Point => [
      bendX + 2.34 * cos(a) * t,
      -0.15 - 1.76 * Math.sqrt(t),
      17.7 + 3.2 * sin(a) * t,
    ];
    stem(root, (t) => 0.74 - 0.62 * t, 0x385842, 12, 10);
    crown(root(0.86), 0.93, 0x63834f);
  }
  // Tendrils wind around the trunk and spill toward the river.
  for (let j = 0; j < 3; j++) {
    const vine = (t: number): Point => {
      const u = 0.1 + t * 0.52,
        a = 4.1 + t * 3.6 + j * 0.37;
      return stemPoint(willow, u, a, willowRadius(u) + 0.018);
    };
    stem(vine, (t) => 0.032 - 0.018 * t, 0x719258, 44, 6);
    for (let i = 1; i < 24; i++) {
      const [x, y, z] = vine(i / 24);
      const angle = 4.1 + i * 0.15 + j * 0.37;
      const size = 0.28 + 0.1 * sin(i * 2.7 + j);
      if (i % 5 === 0) {
        mound(x, y, z, 0.094, 0.14, 0.094, 0xffc49b, 16);
      } else {
        const side = i % 2 ? 1 : -1;
        surface(4, 12, i % 3 === 0 ? 0x92ac66 : 0x699755, (u, t) => {
          const width = (u * 2 - 1) * size * 0.36 * sin(PI * t) ** 0.66;
          const curl =
            size * (0.28 * sin(t * PI) + 0.35 * t) - Math.abs(width) * 0.27;
          const sweep = side * size * t * 0.65 + width;
          return [
            x + curl * cos(angle) - sweep * sin(angle),
            y - size * t + width * side * 0.64,
            z + curl * sin(angle) + sweep * cos(angle),
            0.85 + 0.22 * sin(PI * t) - 0.18 * u,
          ];
        });
      }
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
          face(left, right, r, l, color, (row > 0 ? 1 : 0.84) - 0.008 * j);
          left = l;
          right = r;
        }
      }
    }
  }
  for (const side of [-1, 1]) {
    const entry: Point = [side * 2.74, 1.52, 3.67];
    stem(
      (t) => [side * (4.9 - 2.16 * t * t), -1.95 + 3.47 * t, 4.34 - 0.67 * t],
      (t) => 0.31 - 0.21 * t,
      0x35473a,
    );
    frond(entry, -side, 2.56, 1.34, -0.84, 0x304d41);
    frond([side * 2.65, -1.62, 1.45], -side, 2.13, -0.9, -0.36, 0x243e36);
    plant([side * 2.65, -1.72, 1.45], 1.98, 9);
    const crown: Point = [side * 3.49, side > 0 ? 1.98 : 2.07, 28.55];
    stem(
      (t) => [
        side * (4.8 - 1.31 * t * t),
        -2.27 + (crown[1] + 2.27) * t,
        28.64 - 0.09 * t,
      ],
      (t) => 0.46 - 0.32 * t,
      0x374b3d,
    );
    frond(
      crown,
      -side,
      side > 0 ? 1.85 : 1.57,
      side > 0 ? 1.22 : 1.05,
      -0.46,
      0x243e36,
    );
    frond(crown, -side, side > 0 ? 2.1 : 2.32, 0.34, 0.01, 0x425f4b);
    frond(crown, -side, side > 0 ? 2.71 : 2.65, 0.11, 0.47, 0x788351);
    const bank: Point = [side * 3.01, -1.8, 28.48];
    frond(bank, -side, side > 0 ? 2.56 : 2.87, 0.02, -0.44, 0x2a423b);
    frond(
      bank,
      -side,
      side > 0 ? 1.77 : 1.87,
      side > 0 ? -0.29 : -0.43,
      -0.27,
      0x485e42,
    );
    limb([side * 3.45, -2.22, 28.6], bank, 0.12, 0.05, 0x324638);
    plant([side * 3.87, -1.67, 28.44], 1.27, 10);
    frond(
      [side * 3.33, -1.58, 28.55],
      -side,
      side > 0 ? 1.23 : 1.38,
      side > 0 ? -0.71 : -0.81,
      -0.29,
      0x375443,
    );
  }
  for (const side of [-1, 1]) {
    // Understorey on the outer slopes, beyond the stream-side plants.
    for (let i = 0; i < 24; i++) {
      const z = i * 1.48 + 1;
      const x = shore(side, z) + side * (3.7 + random() * 3);
      plant([x, -1.65, z], 2.7, 6);
    }
    const branch: Point = [side * 3.08, 2.28, 5.9];
    stem(
      (t) => [side * (5.62 - 2.54 * t * t), -1.88 + 4.16 * t, 6.39 - 0.49 * t],
      (t) => 0.4 - 0.33 * t,
      0x2d4339,
    );
    frond(branch, -side, 2.96, 1.42, -1.18, 0x455e44);
    frond(branch, -side, 2.48, 1.93, -0.38, 0x394d3b);
  }
  // A folded blade with a raised midrib, pleats and a rippled edge.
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
      const span = width * Math.sin(PI * t) ** 0.53 * (1.18 - 0.38 * t);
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
      return point(i / 48, sign * (1 + 0.026 * sin(i * 0.58 + sign)));
    };
    for (let i = 0; i < 48; i++) {
      const t = i / 48,
        u = (i + 1) / 48;
      for (const sign of [-1, 1]) {
        const a = point(t, 0),
          b = point(u, 0);
        const light = (sign > 0 ? 0.84 : 1) * (0.985 + 0.018 * sin(i * 1.4));
        face(a, rim(i, sign), rim(i + 1, sign), b, color, light);
        if (i % 4 === 0) {
          const vein = (t: number, lane: number): Point => {
            const v = point(t, lane);
            v[2] -= 0.016;
            return v;
          };
          face(
            vein(t, 0),
            vein(t + 0.059, sign * 0.87),
            vein(t + 0.004, 0),
            null,
            0xbbc481,
            0.74,
          );
        }
      }
      limb(
        point(t, 0),
        point(u, 0),
        0.015 * (1 - t),
        0.015 * (1 - u),
        0xc2b777,
      );
    }
  }
  const entrance: number[] = [];
  for (const side of [-1, 1]) {
    entrance.push(count);
    const shift = side * 0.12;
    limb(
      [2.8 * side, -2.22, 0.45],
      [2.8 * side, 2.48, 0.45],
      0.26,
      0.12,
      0x353f30,
    );
    broadLeaf(side, -1.81, 0.62 + shift, 3.31, 2.4 + shift, 0.86, 0x639366);
    broadLeaf(side, 1.96, -0.23 - shift, 3.26, 2.16 - shift, 0.97, 0x386b53);
    broadLeaf(side, 1.27, 1.66, 3.42, 1.98, 0.86, 0x86a260);
    broadLeaf(side, -1.87, -1.22, 3.62, 1.94, 0.9, 0x2a4d42);
    broadLeaf(side, 1.44, -0.92 + shift, 2.99, 1.79 + shift, 0.61, 0x3b6553);
    broadLeaf(
      side,
      -1.24,
      0.37 - shift,
      3.04,
      1.48 - shift,
      0.66,
      side < 0 ? 0x55865e : 0x347061,
    );
    frond([side * 2.8, 0.84, 0.45], -side, 2.33, 0.83 - shift, 0.54, 0x254438);
    frond(
      [side * 2.8, -1.45, 0.45],
      -side,
      2.51,
      -0.76 + shift,
      0.54,
      0x2e4134,
    );
  }
  const waterStart = count;
  // The second attribute on water vertices stores distance from the shore.
  function section(z: number) {
    const a = shore(-1, z),
      b = shore(1, z);
    return [a, a + 0.25, a + 0.9, (a + b) / 2, b - 0.9, b - 0.25, b].map((x) =>
      vertex(x, waterLevel, z, Math.min(x - a, b - x), 0, 0),
    );
  }
  let row = section(start);
  for (let i = 1; i <= (end - start) / step; i++) {
    const next = section(start + i * step);
    for (let j = 0; j < row.length - 1; j++) {
      triangle(row[j], row[j + 1], next[j]);
      triangle(next[j], row[j + 1], next[j + 1]);
    }
    row = next;
  }
  return {
    data: vertices.subarray(0, used),
    indices: indices.subarray(0, count),
    fallsStart,
    treesStart,
    entrance,
    waterStart,
  };
}
