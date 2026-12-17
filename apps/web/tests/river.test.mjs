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

test("the rendered water and both banks meet along their entire length", () => {
  const { data, waterStart } = forest();
  assert(data.every(Number.isFinite));
  const edge = new Set();
  for (let i = 0; i < waterStart * 6; i += 6) {
    if (data[i + 1] === Math.fround(waterLevel))
      edge.add([data[i], data[i + 2]].join());
  }
  const wet = new Set();
  for (let i = waterStart * 6; i < data.length; i += 6) {
    assert.equal(data[i + 1], Math.fround(waterLevel));
    if (data[i + 3] === 0) {
      const key = [data[i], data[i + 2]].join();
      assert(edge.has(key), `gap in shoreline at ${key}`);
      wet.add(key);
    }
  }
  assert(wet.size > 200);
});
