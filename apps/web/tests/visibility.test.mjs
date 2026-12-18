import assert from "node:assert/strict";
import test from "node:test";
import { batches, visibleRanges } from "../src/components/visibility.ts";
import {
  camera,
  canopyDepth,
  projectWindow,
  view,
  waterLevel,
} from "../src/components/river.ts";
import { forest } from "../src/components/terrain.ts";

test("the camera keeps visible triangles on both sides of the devices and in reflections", () => {
  const { data, indices, treesStart, entrance } = forest();
  const groups = batches(data, indices, treesStart, entrance[0]);
  for (const ms of [0, 3200, 5100, 6800, 9000]) {
    const eye = camera(ms);
    const s = Math.sin(eye.yaw),
      c = Math.cos(eye.yaw);
    for (const aspect of [0.56, 1.576]) {
      const plane = canopyDepth(projectWindow(eye, aspect).depth);
      const shown = new Uint8Array(entrance[0]);
      for (const [near, far, mirror, flag] of [
        [0.07, plane, false, 1],
        [plane, Infinity, false, 2],
        [0.07, Infinity, true, 4],
      ]) {
        let end = treesStart;
        visibleRanges(
          groups,
          eye,
          aspect,
          near,
          far,
          mirror,
          (start, count) => {
            assert(start >= end && start + count <= shown.length);
            assert.equal(start % 3, 0);
            assert.equal(count % 3, 0);
            end = start + count;
            for (let i = start; i < end; i++) shown[i] |= flag;
          },
        );
      }
      // Compare the batch decisions with individual points in camera space.
      for (let i = treesStart; i < shown.length; i += 7) {
        const offset = 6 * indices[i];
        const x = data[offset] - eye.x,
          y = data[offset + 1],
          z = data[offset + 2] - eye.z;
        const depth = x * s + z * c;
        if (depth < 0.07 || Math.abs(x * c - z * s) * view > aspect * depth)
          continue;
        if (Math.abs(y - eye.y) * view <= depth)
          assert(shown[i] & (depth < plane ? 1 : 2));
        if (Math.abs(2 * waterLevel - y - eye.y) * view <= depth)
          assert(shown[i] & 4);
      }
      if (ms === 9000) {
        assert(plane < -waterLevel * view);
        assert(shown.subarray(treesStart).includes(0));
      }
    }
  }
});
