// All positions use metres. The camera travels upstream along +Z.
export const waterLevel = -2.18;
export const view = 1.43;
export const finish = 26;
const { sin, cos, PI } = Math;

export function channel(z: number) {
  if (z <= 0 || z >= finish) return 0;
  const t = z / finish;
  return -sin(2 * PI * t) * sin(PI * t) * (4.66 - 1.7 * sin(2 * PI * t));
}

export function shore(side: number, z: number) {
  const width =
    2.65 +
    0.25 * cos(0.87 * z + side) +
    0.17 * sin(1.76 * z + side * 2) +
    0.1 * sin(z * 3.2);
  // Beyond the last bend the river opens into a pool.
  return channel(z) + side * (width + Math.max(0, z - 28) * 0.77);
}

// Smooth the turns, then measure the route so bends do not speed up the camera.
function trackX(z: number) {
  if (z < 0 || z > finish) return 0;
  const average = (channel(z - 2) + channel(z + 2) + 2 * channel(z)) / 4;
  const blend = Math.min(1, z / 4, (finish - z) / 4);
  return (channel(z) + (average - channel(z)) * blend) * 0.9;
}
const steps = 260;
const distances = [0];
for (let i = 1; i <= steps; i++) {
  const dz = finish / steps;
  distances.push(
    distances[i - 1] + Math.hypot(dz, trackX(i * dz) - trackX((i - 1) * dz)),
  );
}

export function camera(ms: number) {
  const t = Math.max(0, Math.min(1, ms / 8750));
  const along =
    distances[steps] *
    (t * t * (3 - 2 * t) +
      0.44 * t * (1 - t) * (1 - t) -
      1.47 * t * t * (1 - t) * (1 - t));
  const i = distances.findIndex((d) => d >= Math.min(along, distances[steps]));
  const fraction =
    i > 0 ? (along - distances[i - 1]) / (distances[i] - distances[i - 1]) : 1;
  const z = (finish * (i - 1 + fraction)) / steps;
  const x = trackX(z);
  const y = 0.16 * sin((3 * PI * z) / finish);
  // Look into the bend, then turn towards the clearing as it comes into view.
  const turn = Math.max(0, Math.min(1, (z - 12) / 7));
  const forward = Math.atan2(trackX(z + 3.2) - x, 9);
  const target = Math.atan2(-x, finish + windowDistance - z);
  const yaw = forward + (target - forward) * turn * turn * (3 - 2 * turn);
  return { x, y, z, yaw };
}

const windowDistance = 3.6;

// The first point of water in the final frame is 3.12 m from the eye.
// Keep it behind both previews, with the framing fronds in front.
export function canopyDepth(depth: number) {
  return depth - windowDistance - waterLevel * view - 0.05;
}

// The two devices share a plane facing the viewer.
export function projectWindow(eye: ReturnType<typeof camera>, aspect: number) {
  const distance = windowDistance;
  const dz = finish + distance - eye.z;
  const depth = dz * cos(eye.yaw) - eye.x * sin(eye.yaw);
  return {
    x:
      ((-eye.x * cos(eye.yaw) - dz * sin(eye.yaw)) * view) /
      (2 * aspect * depth),
    y: (eye.y * view) / (2 * depth),
    scale: distance / depth,

    depth,
  };
}
