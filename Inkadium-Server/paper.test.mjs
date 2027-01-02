// Paper of new pages, edges of endless paper, and the small rules of bars, windows and the start.
import { test } from "node:test";
import assert from "node:assert/strict";
import { Edge, convert, newPaper, panRange, sheetsFor } from "./public/app/paper.js";
import { a4 } from "./public/app/geo.js";
import { arrangement, merge } from "./public/app/bars.js";
import { clamp } from "./public/app/resize.js";
import { startProblem, stored } from "./public/app/dom.js";

const item = (box, more) => ({ id: crypto.randomUUID(), kind: "Rechteck", box, points: [], value: "", ink: { width: 1 }, ...more });

test("Neue Seiten: A4, auch nach der alten Voreinstellung, eine eigene Wahl bleibt", () => {
  const pick = (saved) => [newPaper(saved).paper, newPaper(saved).sheets];
  assert.deepEqual(pick({}), ["A4 Hoch", 1]);
  assert.deepEqual(pick({ paper: "Endlos" }), ["A4 Hoch", 1]);
  assert.deepEqual(pick({ paper: "A4 Quer" }), ["A4 Quer", 1]);
  assert.deepEqual(pick({ paperV: 2, paper: "Endlos", sheets: 4 }), ["Endlos", 4]);
  assert.deepEqual(pick({ paperV: 2, paper: "Letter", sheets: 99 }), ["A4 Hoch", 10]);
  assert.equal(newPaper({ sheets: "x" }).sheets, 1);
});

test("Endlos an und aus ohne Verlust", () => {
  const inside = item([[10, 900], [100, 50]]), endless = { paper: "Endlos", items: [inside] };
  const sheets = convert(endless, "A4 Hoch");
  assert.deepEqual([sheets.paper, sheets.sheets, sheets.items], ["A4 Hoch", 2, [inside]]);
  assert.deepEqual(convert(sheets, "Endlos"), endless);
  // What lies beside the sheet comes onto it, together.
  const beside = convert({ paper: "Endlos", items: [item([[-200, -40], [100, 50]]), item([[100, 0], [50, 50]])] }, "A4 Hoch");
  assert.deepEqual(beside.items.map((t) => t.box[0]), [[0, 0], [300, 40]]);
  // Wider than a sheet: landscape, wider than that: not at all.
  assert.equal(sheetsFor({ items: [item([[0, 0], [700, 10]])] }, "A4 Hoch"), "A4 Quer");
  assert.equal(sheetsFor({ items: [item([[0, 0], [300, 10]])] }, "A4 Quer"), "A4 Quer");
  assert.equal(sheetsFor({ items: [item([[0, 0], [300, 10]])] }, "Endlos"), "A4 Hoch");
  assert.equal(convert({ paper: "Endlos", items: [item([[0, 0], [2000, 10]])] }, "A4 Quer"), null);
  // A wide heading of endless paper does not make the sheet landscape.
  const title = item([[40, 30], [700, 17]], { kind: "Text", role: "title", textWidth: 700 });
  assert.equal(sheetsFor({ items: [title] }, "A4 Hoch"), "A4 Hoch");
  assert.equal(convert({ paper: "Endlos", items: [title] }, "A4 Hoch").items[0].box[1][0], a4[0] - 80);
});

test("Endloses Papier öffnet erst beim zweiten Zug", () => {
  const range = panRange({ paper: "Endlos", items: [] }, 1, [800, 600]), edge = new Edge();
  assert.deepEqual(range.hi, [(800 - a4[0]) / 2, 50]);
  assert.deepEqual(range.lo, [range.hi[0], 600 - 18 - a4[1]]);
  // A sheet of A4 goes on as before: nothing holds to the right and below.
  assert.deepEqual(panRange({ paper: "A4 Hoch", items: [] }, 1, [800, 600]).lo, [-Infinity, -Infinity]);
  // Content beyond the sheet widens the border.
  const wider = panRange({ paper: "Endlos", items: [item([[900, 0], [100, 10]])] }, 1, [800, 600]);
  assert.equal(wider.lo[0], 800 - 18 - 1000);
  for (const [k, way] of [[0, 1], [0, -1], [1, 1], [1, -1]]) {
    const at = [range.hi[0], range.hi[1]];
    if (way < 0) at[k] = range.lo[k];
    const other = new Edge();
    other.begin(at, range, 0);
    assert.equal(other.move(k, at[k], way * 100, range), at[k], "hält");
    other.end(10);
    other.begin(at, range, 500);
    assert.equal(other.move(k, at[k], way * 100, range), at[k] + way * 100, "öffnet");
    other.begin(at, range, 5000);
    assert.equal(other.move(k, at[k], way * 100, range), at[k], "später wieder zu");
  }
  edge.begin(range.hi, range, 0);
  assert.equal(edge.clamp(0, 500, range), range.hi[0]);
});

test("Leisten: Reihenfolge, Unverzichtbares, neue Einträge", () => {
  assert.deepEqual(merge(["c", "a", "weg"], ["a", "b", "c", "neu"]), ["c", "neu", "a", "b"]);
  assert.deepEqual(merge(["b", "a"], ["a", "b", "neu"]), ["b", "neu", "a"]);
  assert.deepEqual(merge(undefined, ["a", "b"]), ["a", "b"]);
  assert.deepEqual(arrangement(["a", "b"], { hidden: ["a", "b"] }, ["a"]).hidden, ["b"]);
});

test("Fenstergröße und Startfehler", () => {
  assert.deepEqual([clamp(100, 220, 800), clamp(900, 220, 800), clamp(500, 220, 200)], [220, 800, 200]);
  assert.match(startProblem(new DOMException("denied", "SecurityError")), /Speicher.*gesperrt.*Ursache: denied/);
  assert.match(startProblem(Error("Netz weg")), /Internetverbindung.*Netz weg/);
  globalThis.window = { localStorage: { getItem: () => "{kaputt" } };
  assert.deepEqual(stored("x", []), []);
  delete globalThis.window;
});
