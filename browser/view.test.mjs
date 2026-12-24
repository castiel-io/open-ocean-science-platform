import test from "node:test";
import assert from "node:assert/strict";
import { surface } from "./surface.mjs";

const view = {op: "view", origin_m: [12000000, 0, 0], direction: [-1, 0, 0],
  up: [0, 0, 1], fov_y_deg: 55, width: 1280, height: 720, max_level: 12,
  max_tiles: 128, max_checks: 2048, tile_px: 180};

test("camera selection respects both budgets and the mesh seam contract", () => {
  const a = surface(view);
  assert.equal(a.kind, "view");
  assert.ok(a.tiles.length > 0 && a.tiles.length <= view.max_tiles);
  assert.ok(a.checks <= view.max_checks);
  for (const {level, x, y, stitch} of a.tiles) {
    assert.ok(level <= view.max_level);
    const m = surface({op: "mesh", level, x, y, stitch, n: 3, heights_m: Array(9).fill(0)});
    assert.ok(m.triangles.length > 0);
  }
  assert.deepEqual(surface(view), a);
  assert.equal(surface({...view, direction: [1, 0, 0]}).tiles.length, 0);
  assert.throws(() => surface({...view, up: view.direction}));
  assert.throws(() => surface({...view, max_tiles: 7}));
});
