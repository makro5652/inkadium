import { test } from "node:test";
import assert from "node:assert/strict";
import { cut } from "./public/app/course-tools.js";

test("Teilstück und ganzer Strich zwischen zwei weit entfernten Punkten", () => {
  const s = { points: [[0, .5], [1, .5]], width: 3 };
  for (const radius of [4, 10, 24]) {
    const parts = cut(s, .5, .5, 1000, 450, radius, false);
    assert.equal(parts.length, 2);
    assert.equal(parts[0].points.at(-1)[0], .5 - radius / 1000);
    assert.equal(parts[1].points[0][0], .5 + radius / 1000);
  }
  assert.deepEqual(cut(s, .5, .5, 1000, 450, 10, true), []);
  assert.equal(cut(s, .5, .1, 1000, 450, 10, true)[0], s);
  assert.deepEqual(cut({ points: [[0,0],[0,0]] }, 0, 0, 400, 400, 4, false), []);
});

test("Großes Arbeitsblatt mit 100.000 Punkten", (t) => {
  const strokes = Array.from({length: 1000}, (_, i) => ({
    width: 2, color: "#000000", points: Array.from({length: 100}, (_, j) => [j / 99, i / 1000]),
  }));
  const times = [];
  for (let n = 0; n < 21; n++) {
    const start = performance.now();
    const result = strokes.flatMap((s) => cut(s, .5, .5, 1200, 1600, 10, false));
    times.push(performance.now() - start);
    assert.equal(result.length, 1013);
  }
  times.sort((a,b) => a-b);
  t.diagnostic("Radierpunkt, 21 Durchgänge, Median " + times[10].toFixed(2) + " ms, p95 " + times[19].toFixed(2) + " ms");
});
