import assert from "node:assert/strict";
import test from "node:test";
import {
  camera,
  finish,
  projectWindow,
  shore,
  waterLevel,
} from "../src/components/river.ts";
import { forest } from "../src/components/terrain.ts";

test("camera follows the river from the first frame and stops in the clearing", () => {
  let previous = camera(0);
  for (let ms = 5; ms <= 8750; ms += 5) {
    const pose = camera(ms);
    assert(pose.z > previous.z);
    assert(Math.hypot(pose.x - previous.x, pose.z - previous.z) < 0.03);
    assert(Math.abs(pose.yaw - previous.yaw) < 0.01);
    for (const side of [-1, 1]) {
      assert(
        side * (shore(side, pose.z) - pose.x) > 1.4,
        `bank too close at ${ms} ms`,
      );
    }
    previous = pose;
  }
  assert.equal(previous.z, finish);
  assert.deepEqual(camera(9000), previous);
  const window = projectWindow(previous, 1.576);
  assert(
    Math.abs(window.x) + Math.abs(window.y) + Math.abs(window.scale - 1) < 1e-8,
  );
});

test("the mesh shares vertices without crossing material boundaries", () => {
  const { data, indices, fallsStart, treesStart, entrance, waterStart } =
    forest();
  const vertices = data.length / 6;
  assert(Number.isInteger(vertices));
  // Include the index buffer in the cost of the upload.
  assert(data.byteLength + indices.byteLength < indices.length * 6 * 4 * 0.6);
  let first = 0,
    nextVertex = 0;
  for (const end of [
    fallsStart,
    treesStart,
    ...entrance,
    waterStart,
    indices.length,
  ]) {
    assert(end > first && end % 3 === 0);
    const startVertex = nextVertex;
    for (let i = first; i < end; i++) {
      const index = indices[i];
      assert(index >= startVertex && index < vertices);
      nextVertex = Math.max(nextVertex, index + 1);
    }
    first = end;
  }
  assert.equal(nextVertex, vertices);
});

test("the rendered water and both banks meet along their entire length", () => {
  const { data, indices, waterStart } = forest();
  assert(data.every(Number.isFinite));
  const edge = new Set();
  for (const index of indices.subarray(0, waterStart)) {
    const i = index * 6;
    if (data[i + 1] === Math.fround(waterLevel))
      edge.add([data[i], data[i + 2]].join());
  }
  const wet = new Set();
  for (const index of indices.subarray(waterStart)) {
    const i = index * 6;
    assert.equal(data[i + 1], Math.fround(waterLevel));
    if (data[i + 3] === 0) {
      const key = [data[i], data[i + 2]].join();
      assert(edge.has(key), `gap in shoreline at ${key}`);
      wet.add(key);
    }
  }
  assert(wet.size > 200);
});
