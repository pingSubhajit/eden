import { view, waterLevel, type camera } from "./river.ts";

// Contiguous groups share one vertex buffer. Bound each group once so the
// camera can skip whole stretches of forest as it rounds the bend.
export function batches(
  data: Float32Array,
  indices: Uint32Array,
  first: number,
  end: number,
) {
  const result = [];
  const stride = 6;
  const size = 384 * 3;
  for (let start = first; start < end; start += size) {
    const stop = Math.min(end, start + size);
    let left = Infinity,
      bottom = Infinity,
      back = Infinity;
    let right = -Infinity,
      top = -Infinity,
      front = -Infinity;
    for (let j = start; j < stop; j++) {
      const i = indices[j] * stride;
      left = Math.min(left, data[i]);
      right = Math.max(right, data[i]);
      bottom = Math.min(bottom, data[i + 1]);
      top = Math.max(top, data[i + 1]);
      back = Math.min(back, data[i + 2]);
      front = Math.max(front, data[i + 2]);
    }
    result.push({
      start,
      stop,
      x: (left + right) / 2,
      y: (bottom + top) / 2,
      z: (back + front) / 2,
      // Leave room for the full sway of the canopy in the vertex shader.
      rx: (right - left) / 2 + 0.018 * Math.max(0, top - 2),
      ry: (top - bottom) / 2,
      rz: (front - back) / 2,
    });
  }
  return result;
}

export function visibleRanges(
  groups: ReturnType<typeof batches>,
  eye: ReturnType<typeof camera>,
  aspect: number,
  near: number,
  far: number,
  mirror: boolean,
  draw: (first: number, count: number) => void,
) {
  const c = Math.cos(eye.yaw),
    s = Math.sin(eye.yaw);
  let first = 0,
    end = 0;
  for (const b of groups) {
    const x = b.x - eye.x,
      z = b.z - eye.z;
    const depth = s * x + c * z,
      radius = Math.abs(s) * b.rx + Math.abs(c) * b.rz;
    const maxZ = depth + radius;
    if (maxZ < near || depth - radius > far) continue;
    const dx =
      Math.abs(c * x - s * z) - Math.abs(c) * b.rx - Math.abs(s) * b.rz;
    if (dx * view > aspect * maxZ) continue;
    const y = (mirror ? 2 * waterLevel - b.y : b.y) - eye.y;
    if ((Math.abs(y) - b.ry) * view > maxZ) continue;
    if (b.start !== end) {
      if (end > first) draw(first, end - first);
      first = b.start;
    }
    end = b.stop;
  }
  if (end > first) draw(first, end - first);
}
