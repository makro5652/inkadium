import { test } from "node:test";
import assert from "node:assert/strict";
import { cut, feedbackDraft, payload } from "./public/app/course-tools.js";
import { anonState, classPage, coverRect, parseRubric, rubricLines } from "./public/app/grading.js";
import { media } from "./public/app/store.js";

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

test("Bewertungsraster: Zeilen lesen und Punkte zum Server schicken", () => {
  assert.deepEqual(parseRubric("Beobachtung 3\n\n Deutung: 4,5 \n"), [{ name: "Beobachtung", max: 3 }, { name: "Deutung", max: 4.5 }]);
  assert.throws(() => parseRubric("Ohne Punkte"));
  assert.equal(rubricLines(parseRubric("Fachsprache 2,5")), "Fachsprache 2,5");
  const scores = [{ name: "a", max: 3, points: "2,5", comment: "" }, { name: "b", max: 1, points: "", comment: "x" }];
  assert.deepEqual(payload({ text: "t", points: "", scores }).scores.map((s) => s.points), [2.5, null]);
  assert.equal(payload({ text: "t", points: "", scores: [{ points: "zwei" }] }), null);
  assert.deepEqual(payload({ text: "t", points: "7,5" }), { text: "t", points: 7.5, scores: null });
});

test("Klassenfenster: nur Sichtbares, keine privaten Felder", () => {
  const page = { id: "P", name: "Geheimer Titel", paper: "A4 Hoch", grid: "Kariert", off: ["Lösung"], course: 1,
    layers: [{ name: "Notizen", opacity: 0.5, locked: true }, { name: "Lösung", opacity: 1 }],
    items: [
      { id: "1", kind: "Text", recordingID: "ton.m4a", second: 3, asset: "a.png" },
      { id: "2", kind: "Bild", hidden: true, asset: "privat.png" },
      { id: "3", kind: "Bild", layer: "Lösung", asset: "aus.png" },
      { id: "4", kind: "Bild", index: 1, asset: "b.png", note: "geheim", marks: { 1: [{ id: "5", kind: "Text" }, { id: "6", kind: "Text", hidden: true }], 2: [{ id: "7", kind: "Text" }] } },
      { id: "8", kind: "Rechteck", role: "klebeband", layer: "Lösung" },
      { id: "9", kind: "Link", label: "Seite", value: "https://geheim.example", asset: "" },
      { id: "10", kind: "Datei", asset: "loesung.docx" },
    ] };
  const sent = classPage(page);
  assert.deepEqual(Object.keys(sent).sort(), ["grid", "id", "items", "layers", "paper", "sheets", "tint"]);
  assert.deepEqual(sent.items.map((t) => t.id), ["1", "4", "8", "9", "10"]);
  assert.deepEqual(media(sent), ["a.png", "b.png"]);
  // Nothing that is not drawn: no name of a hidden layer, no further sheets of a PDF, no unknown field.
  assert.ok(!/Lösung|geheim|locked|docx/.test(JSON.stringify(sent)), JSON.stringify(sent));
  assert.equal(sent.layers.length, 2);
  assert.deepEqual(Object.keys(sent.items[1].marks), ["1"]);
  assert.deepEqual(sent.items[1].marks[1].map((t) => t.id), ["5"]);
});

test("Anonym zeigen: nur das Ende der gezeigten Lösung zählt", async (t) => {
  const seen = [], listen = anonState("u", (picture) => seen.push(picture)), a = new BroadcastChannel("inkadium-anon-u"), b = new BroadcastChannel("inkadium-anon-u");
  t.after(() => { a.close(); b.close(); listen.close(); });
  const settle = () => new Promise((ok) => setTimeout(ok, 50));
  a.postMessage({ show: "A", id: "1" }); await settle();
  b.postMessage({ show: "B", id: "2" }); await settle();
  a.postMessage({ end: "1" }); await settle();
  assert.deepEqual([seen, listen.shown()], [["A", "B"], true]);
  b.postMessage({ end: "2" }); await settle();
  assert.deepEqual([seen.at(-1), listen.shown()], [null, false]);
});

test("Abdecken: ohne Rahmen gerechnet, im Zweifel größer", () => {
  // A preview of 100 × 200 screen points inside a border of 1, for a picture of 1000 × 2000.
  const canvas = { width: 1000, height: 2000, clientWidth: 100, clientHeight: 200, clientLeft: 1, clientTop: 1, getBoundingClientRect: () => ({ left: 10, top: 20 }) };
  assert.deepEqual(coverRect(canvas, { clientX: 11, clientY: 21 }, { clientX: 61, clientY: 41 }), [0, 0, 510, 210]);
  const [x, y, w, h] = coverRect(canvas, { clientX: 61.4, clientY: 41.4 }, { clientX: 111, clientY: 221 });
  assert.ok(x <= 494 && y <= 194 && x + w === 1000 && y + h === 2000);
});

test("Rückmeldung: lokale Gesamtpunkte ohne Raster gehen nicht verloren", async () => {
  const store = new Map();
  Object.defineProperty(globalThis, "localStorage", { configurable: true, value: { getItem: (k) => store.get(k) ?? null, setItem: (k, v) => store.set(k, String(v)), removeItem: (k) => store.delete(k) } });
  const key = "inkadium:feedback:u:1", typed = JSON.stringify({ text: "Gut", points: "6", rev: 0 });
  store.set(key, typed);
  const p = {}, sent = [];
  const draft = feedbackDraft({
    user: "u", job: { id: "1" }, draft: { text: "", points: null, rev: 0, scores: null }, legacy: "old",
    text: { value: "" }, status: {}, clash: { hidden: true, querySelector: (s) => (s === "p" ? p : null) },
    grid: { read: () => [{ name: "a", max: 10, points: "", comment: "" }], show() {}, lock() {} },
    send: async (d) => { sent.push(d); return { rev: 1 }; }, fetch: async () => null,
  });
  await new Promise((ok) => setTimeout(ok, 400));
  assert.deepEqual([draft.conflict(), sent.length, store.get(key)], [true, 0, typed]);
  assert.match(p.textContent, /Gesamtpunkte ohne Aufschlüsselung: 6/);
});
