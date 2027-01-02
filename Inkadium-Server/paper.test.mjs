// Paper of new pages, edges of endless paper, and the small rules of bars, windows and the start.
import { test } from "node:test";
import assert from "node:assert/strict";
import { Edge, convert, newPaper, panRange, printRects, sheetsFor } from "./public/app/paper.js";
import { a4, sizes } from "./public/app/geo.js";
import { arrangement, barScale, merge, reorder } from "./public/app/bars.js";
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
  assert.deepEqual(convert(sheets, "Endlos"), { ...endless, sheets: 2 }); // Kept for the way back.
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

// Everything lies on a sheet and does not cross into the next one.
const onSheets = (page) => {
  const [w, h] = sizes[page.paper];
  for (const t of page.items) {
    const [[x, y], [width, height]] = t.box, sheet = Math.floor(y / h);
    assert.ok(x >= 0 && x + width <= w + 0.5 && y >= 0 && y + height <= (sheet + 1) * h + 0.5 && sheet < (page.sheets ?? 1), `${page.paper}: ${JSON.stringify(t.box)}`);
  }
};

test("Befund 7: kein Papierwechsel lässt Inhalt außerhalb oder verliert leere Blätter", () => {
  // Low on an upright sheet, then turned.
  const low = { id: "p1", paper: "A4 Hoch", items: [item([[50, 100], [100, 20]]), item([[50, 750], [100, 20]])] };
  const turned = convert(low, "A4 Quer");
  assert.equal(turned.sheets, 2);
  onSheets(turned);
  assert.deepEqual(turned.items[0], low.items[0]);
  // Right on a turned sheet, then upright. A group stays together.
  const group = [item([[700, 100], [80, 20]], { group: "g" }), item([[650, 130], [60, 20]], { group: "g" })];
  const right = { id: "p2", paper: "A4 Quer", items: group };
  const upright = convert(right, "A4 Hoch");
  onSheets(upright);
  assert.equal(upright.items[0].box[0][0] - upright.items[1].box[0][0], 50);
  // Empty sheets stay, also over endless paper.
  const three = { id: "p3", paper: "A4 Hoch", sheets: 3, items: [item([[10, 10], [50, 20]])] };
  assert.equal(convert(three, "A4 Quer").sheets, 3);
  assert.equal(convert(convert(three, "Endlos"), "A4 Hoch").sheets, 3);
  assert.equal(convert(convert(three, "Endlos"), "A4 Quer").sheets, 3);
  // What fits where it is stays there, and what lies on the next sheet stays on the next.
  const marked = { id: "p4", paper: "A4 Hoch", sheets: 2, items: [item([[10, 100], [300, 200]]), item([[20, 900], [50, 10]])] };
  const moved = convert(marked, "A4 Quer");
  assert.deepEqual(moved.items[0], marked.items[0]);
  assert.ok(Math.abs(moved.items[1].box[0][1] - (900 - sizes["A4 Hoch"][1] + sizes["A4 Quer"][1])) < 0.01);
  // Out of endless paper nothing moves while it fits the width, also across the edge of two sheets.
  const across = { id: "p9", paper: "Endlos", items: [item([[50, 800], [100, 900]])] };
  assert.deepEqual(convert(across, "A4 Hoch").items, across.items);
  assert.equal(convert(across, "A4 Hoch").sheets, 3);
  // What would be covered goes below.
  const covered = convert({ id: "p10", paper: "A4 Quer", items: [item([[0, 10], [100, 40]]), item([[700, 10], [60, 40]]), item([[520, 10], [60, 40]])] }, "A4 Hoch");
  onSheets(covered);
  const [, b1, b2] = covered.items.map((t) => t.box);
  assert.ok(Math.abs(b1[0][1] - b2[0][1]) >= 40, JSON.stringify(covered.items.map((t) => t.box)));
  // Too wide or too high for one sheet: refused.
  assert.equal(convert({ id: "p5", paper: "A4 Hoch", items: [item([[0, 0], [100, 700]])] }, "A4 Quer"), null);
  assert.equal(convert({ id: "p6", paper: "A4 Quer", items: [item([[0, 0], [700, 10]])] }, "A4 Hoch"), null);
  assert.equal(convert({ id: "p7", paper: "Endlos", items: [item([[0, 0], [900, 20]])] }, "A4 Hoch"), null);
  // A heading never stands in the way.
  const title = item([[40, 30], [762, 17]], { kind: "Text", role: "title", textWidth: 762 });
  onSheets(convert({ id: "p8", paper: "A4 Quer", items: [title] }, "A4 Hoch"));
  // A printout gets a sheet in its size.
  const print = item([[40, 600], [446, 631]], { kind: "Bild", locked: true });
  const printed = convert({ id: "p11", paper: "Endlos", items: [print] }, "A4 Hoch");
  onSheets(printed);
  assert.deepEqual(printed.items[0].box[1], [446, 631]);
  // Print frames stay behind, so with one nothing is moved.
  const frame = item([[0, 0], [595, 842]], { kind: "Druckrahmen" });
  assert.equal(convert({ id: "p12", paper: "Endlos", items: [item([[700, 10], [60, 40]]), frame] }, "A4 Hoch"), null);
  assert.deepEqual(convert({ id: "p13", paper: "Endlos", items: [item([[70, 10], [60, 40]]), frame] }, "A4 Hoch").items[1], frame);
});

test("Befund 13: A4 rechnet keine Ausdehnung", () => {
  let read = 0;
  const page = { paper: "A4 Hoch", get items() { read++; return []; } };
  panRange(page, 1, [800, 600]);
  assert.equal(read, 0);
});

test("Befund 11: Favoriten behalten ihren Platz, auch wenn sie gerade fehlen", () => {
  const order = reorder(["a", "Lieblingsstift", "b", "c"], ["c", "a", "b"]);
  assert.deepEqual(merge(order, ["a", "b", "c", "Lieblingsstift"]), ["c", "a", "Lieblingsstift", "b"]);
});

test("Größe der Leisten: Grenzen und alte Wahl", () => {
  assert.deepEqual([barScale(), barScale(undefined, "Klein"), barScale(undefined, "Normal"), barScale(undefined, "Groß")], [100, 75, 100, 120]);
  assert.deepEqual([barScale(20), barScale(999), barScale(83), barScale("x"), barScale(110, "Klein")], [60, 140, 85, 100, 110]);
});

// Shared cases, the same in PaperTests.swift.
const endless = (items, sheets) => ({ id: crypto.randomUUID(), paper: "Endlos", ...(sheets ? { sheets } : {}), items });
const area = (x, y, w, h, kind = "Rechteck", more) => item([[x, y], [w, h]], { kind, ...more });

test("Befund 6: eine breite Überschrift entscheidet das Format nicht und verdeckt das Datum nicht", () => {
  const title = area(40, 30, 762, 17, "Text", { role: "title", textWidth: 762 }), date = area(40, 55, 150, 12, "Text", { role: "date" });
  const page = endless([title, date]);
  assert.equal(sheetsFor(page, "A4 Hoch"), "A4 Hoch");
  // Measured anew: narrower means two lines.
  const measure = (t, textWidth) => ({ ...t, textWidth, box: [t.box[0], [textWidth, 34]] });
  const [head, under] = convert(page, "A4 Hoch", measure).items;
  assert.ok(Math.abs(head.box[1][0] - (a4[0] - 80)) < 0.01);
  assert.equal(head.box[1][1], 34);
  assert.ok(under.box[0][1] >= head.box[0][1] + head.box[1][1], "Datum darunter");
});

test("Befund 7: die Blattzahl bleibt auf der Endlosseite, auch nach einem Neustart", () => {
  const three = { id: "n1", paper: "A4 Hoch", sheets: 3, items: [area(10, 10, 50, 20)] };
  assert.equal(convert(three, "Endlos").sheets, 3);
  assert.equal(convert(endless([area(10, 10, 50, 20)], 3), "A4 Hoch").sheets, 3);
});

test("Befund 8: Druckrahmen gehen mit dem Inhalt, sonst ändert sich nichts", () => {
  const note = endless([area(0, 842, 595, 842, "Druckrahmen"), area(50, 900, 60, 40)]);
  const moved = convert(note, "A4 Hoch");
  assert.deepEqual([moved.items, moved.sheets], [note.items, 2]);
  assert.equal(convert(endless([area(0, 0, 595, 842, "Druckrahmen"), area(40, 600, 446, 631, "Bild", { locked: true })]), "A4 Hoch"), null);
  const across = { id: "n2", paper: "A4 Quer", sheets: 2, items: [area(0, 400, 500, 300, "Druckrahmen"), area(50, 600, 60, 40)] };
  assert.equal(convert(across, "A4 Hoch"), null);
  assert.deepEqual(printRects({ paper: "A4 Hoch", sheets: 2, items: [area(10, 10, 100, 100, "Druckrahmen")] }), [[10, 10, 100, 100]]);
});
