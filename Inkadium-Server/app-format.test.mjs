import { test } from "node:test";
import assert from "node:assert/strict";
import { a4, paperBox, setPaper } from "./public/app/geo.js";
import { arranged, majorityLandscape, versioned, bounds, finish, hit, matrix, apply } from "./public/app/format.js";
import { brushSamples, seed } from "./public/app/brushes.js";
import { readRich, writeRich } from "./public/app/rtf.js";

test("Seitenformat: Box, Drehung, Treffer, Pinsel", () => {
  const ink = { color: "000000", end: "00A991", gradient: false, width: 4, smooth: 0, enabled: true };
  const line = finish({ id: "a", kind: "Stift", ink, points: [[10, 10], [110, 10]] });
  assert.deepEqual([line.box, line.points], [[[8, 8], [104, 4]], [[2, 2], [102, 2]]]);
  const turned = { ...line, id: "b", angle: Math.PI / 2 };
  assert.deepEqual(bounds(turned).map(Math.round), [58, -42, 4, 104]);
  assert.deepEqual(apply(matrix({ ...line, sx: -1 }), [8, 8]), [112, 8]);
  const page = { items: [line, turned, { ...line, id: "c", locked: true }, { ...line, id: "d", layer: "Lösung" }, { id: "kaputt" }], off: ["Lösung"] };
  assert.equal(hit(page, [30, 10], 1).id, "a");
  assert.equal(hit(page, [60, 50], 1).id, "b");
  assert.equal(hit(page, [30, 10], 1, () => true).id, "c");
  assert.equal(hit(page, [30, 30], 1), null);
  const box = { id: "r", kind: "Rechteck", ink, box: [[0, 0], [100, 100]] };
  assert.equal(hit({ items: [box] }, [50, 50], 1), null);
  assert.equal(hit({ items: [{ ...box, fill: "FF0000" }] }, [50, 50], 1).id, "r");
  // The random numbers of the app, see Grain in Brushes.swift.
  const M = (1n << 64n) - 1n;
  for (const index of [0, 77, 2467287]) {
    let s = ((BigInt(index) + 1n) * 0x9e3779b97f4a7c15n) & M;
    s = ((s ^ (s >> 30n)) * 0xbf58476d1ce4e5b9n) & M;
    s ^= s >> 27n;
    const next = seed(index);
    for (let k = 0; k < 20; k++) {
      s = (s * 6364136223846793005n + 1442695040888963407n) & M;
      assert.equal(next(), Number(s >> 40n) / 16777216);
    }
  }
  // An erased piece keeps the pattern of the whole stroke.
  const dots = { ...line, ink: { ...ink, tip: "Perlen", spacing: 2 } }, piece = { ...dots, points: [[42, 2], [102, 2]], strokeStart: 40, strokeLength: 100 };
  const places = (t) => brushSamples(t).map((s) => [Math.round(s.x), s.index]);
  assert.deepEqual(places(piece), places(dots).filter(([x]) => x >= 42));
});

test("Fassung 4: Ebenen und Pinseldynamik wie in Layers.swift", async () => {
  const ink = { color: "000000", end: "00A991", gradient: false, width: 10, smooth: 0, enabled: true }, v = (page) => versioned({ v: 1, page }).v;
  const t = { id: "a", kind: "Stift", ink, points: [] };
  assert.deepEqual([v({ items: [t] }), v({ items: [t], parent: "x" }), v({ items: [t], sheets: 2 }), v({ items: [t], sheets: 2, layers: [] })], [1, 2, 3, 4]);
  assert.deepEqual([v({ items: [{ ...t, ink: { ...ink, tilt: 0 } }] }), v({ items: [{ ...t, marks: { 1: [{ ...t, ink: { ...ink, scatter: 0.2 } }] } }] }), v({ items: [{ ...t, ink: { ...ink, tilt: null } }], layers: null })], [4, 4, 1]);
  assert.equal(versioned({ v: 4, page: { items: [t] } }).v, 1, "ohne Ebenen wieder für alle lesbar");
  const plain = { v: 1, page: { items: ["B", "A"].map((layer) => ({ ...t, layer })) } }, later = { v: 5, page: { items: [], layers: [] } };
  assert.ok(versioned(plain) === plain && versioned(later) === later);
  // The case of LayerTests.swift, and a layer without a place on top.
  const list = ["B", "A", undefined, "B"].map((layer, i) => ({ id: i, layer }));
  const sorted = (names) => arranged({ items: list, layers: names.map((name) => ({ name })) }).items.map((x) => x.id);
  assert.deepEqual([sorted(["A", "B"]), sorted(["Notizen", "B"])], [[1, 0, 3, 2], [2, 0, 3, 1]]);
  // Brushes of newer apps draw their tip, and erased pieces keep everything.
  globalThis.localStorage ??= { getItem: () => null, setItem() {}, removeItem() {} };
  const { fragments, mirrored } = await import("./public/app/geo.js");
  const studio = { ...finish({ ...t, points: [[0, 0], [200, 0]], layer: "A" }), fremd: 7 };
  studio.ink = { ...ink, tip: "Kreide", nib: "studio.funken", spacing: 0.17, scatter: 0.3, sizeJitter: 0.1, angleJitter: 0.2, hueJitter: 0.4, tilt: 0.5, neu: 1 };
  assert.ok(brushSamples(studio).length > 50);
  const parts = fragments(studio, [100, 0], 10);
  assert.equal(parts.length, 2);
  for (const p of [...parts, ...mirrored(studio, "Vierfach", [0, 0])]) assert.deepEqual([{ ...p.ink, enabled: true }, p.layer, p.fremd], [studio.ink, "A", 7]);
});

test("Striche mit Neigung sind breiter, alle anderen behalten ihre Grenze", async () => {
  globalThis.localStorage ??= { getItem: () => null, setItem() {}, removeItem() {} };
  const { fragments } = await import("./public/app/geo.js");
  const ink = { color: "000000", width: 10, smooth: 0, enabled: true, tip: "Kohle", spacing: 0.17 }, points = Array.from({ length: 11 }, (_, i) => [i * 20, 0]);
  const t = (more, force) => finish({ id: "a", kind: "Stift", ink: { ...ink, ...more }, points, tiltWidths: points.map(() => force) });
  const radius = (t) => Math.round(brushSamples(t)[9].radius * 1000) / 1000;
  assert.deepEqual([radius(t({}, 5)), radius(t({ tilt: 0 }, 5)), radius(t({ tilt: 0.5 }, 5)), radius(t({ tilt: 1 }, 3.6)), radius(t({ tilt: 1 }, 9))], [7.5, 7.5, 18.75, 18, 30]);
  // Frame, hits and eraser follow the visible width.
  const flat = t({ tilt: 1 }, 3.6), plain = t({}, 3.6), pen = t({ tip: undefined, tilt: 1 }, 2);
  assert.deepEqual([flat.box[1][1], plain.box[1][1], pen.box[1][1], t({ tip: undefined, tilt: 1 }, 1).box[1][1]].map(Math.round), [61, 17, 34, 10]);
  assert.ok(hit({ items: [flat] }, [100, 15], 1) && !hit({ items: [plain] }, [100, 15], 1));
  assert.deepEqual([fragments(flat, [100, 15], 4).length, fragments(plain, [100, 15], 4).length, fragments(plain, [100, 5], 4).length], [2, 1, 2]);
});

test("Formatierter Text: lesen, was die App schreibt, und verlustfrei zurück", () => {
  // Written by NSAttributedString on a Mac, shortened.
  const rtf = String.raw`{\rtf1\ansi\ansicpg1252\cocoartf2908
\cocoatextscaling0\cocoaplatform0{\fonttbl\f0\fnil\fcharset0 .AppleSystemUIFont;\f1\froman\fcharset0 TimesNewRomanPS-BoldMT;\f2\fnil\fcharset134 PingFangSC-Regular;}
{\colortbl;\red255\green255\blue255;\red25\green36\blue49;\red255\green236\blue118;}
{\*\expandedcolortbl;;\cssrgb\c12549\c18824\c25098;\cssrgb\c100000\c93333\c53333;}
\pard\tx560\tx1120\li260\fi-260\sl360\slmult1\pardirnatural\qc\partightenfactor0

\f0\fs36 \cf2 \'95 Gr\'f6\'dfe \uc0\u9744  \u55357 \u56832 \
\pard\tx560\pardirnatural\partightenfactor0
\f1\b\fs26\fsmilli13300 \cf2 \cb3 fett\cb1  \f0\b0 H\sub 2\nosupersub O {\field{\*\fldinst{HYPERLINK "https://example.org/a?b=c"}}{\fldrslt \ul Ziel}}\ulnone \\\{x\}
\f2 \'c8\'d5\'b1\'be\'d5\'5a}`.replaceAll("\r", "");
  const runs = readRich(btoa(rtf)), base = { face: "System", size: 18, color: "203040" }, small = { ...base, size: 13.3 };
  assert.deepEqual(runs, [
    { text: "• Größe ☐ 😀\n", ...base, align: "center", hang: 13, line: 1.5, list: "•" },
    { text: "fett", ...small, face: "Times New Roman", bold: true, back: "FFEE88" },
    { text: " ", ...small, face: "Times New Roman", bold: true },
    { text: "H", ...small },
    { text: "2", ...small, sup: -1 },
    { text: "O ", ...small },
    { text: "Ziel", ...small, underline: true, link: "https://example.org/a?b=c" },
    { text: "\\{x}", ...small },
    { text: "日本語", ...small, face: "PingFangSC-Regular" },
  ]);
  assert.deepEqual(readRich(writeRich(runs)), runs);
  assert.equal(writeRich([{ text: "a", size: 12, schatten: 1 }]), null);
  assert.equal(writeRich([{ text: "a", size: 12, link: 'x"}' }]), null);
  // Spacing between paragraphs has no place in a run.
  assert.equal(writeRich(readRich(btoa(String.raw`{\rtf1\ansi{\fonttbl\f0 Arial;}\pard\sa120 \f0\fs24 x}`))), null);
  assert.deepEqual(readRich(btoa("kein RTF")), []);
});

test("Radierer nimmt Teile von Formen weg", async () => {
  // The store of the web app expects a browser.
  globalThis.localStorage ??= { getItem: () => null, setItem() {}, removeItem() {} };
  const { fragments, outlined } = await import("./public/app/geo.js");
  const ink = { color: "000000", width: 2, smooth: 0, enabled: true };
  for (const kind of ["Rechteck", "Ellipse"]) {
    const t = { id: "r", kind, ink, points: [], box: [[0, 0], [200, 100]], fill: "FF0000" };
    assert.equal(hit({ items: [outlined(t)] }, [100, 50], 8), null);
    const open = fragments(t, [100, 0], 10);
    assert.deepEqual(open.map((x) => [x.kind, x.fill]), [["Linie", undefined], ["Linie", undefined]]);
    assert.equal(hit({ items: open }, [100, 0], 5), null);
    for (const p of [[0, 50], [200, 50], [100, 100]]) assert.ok(hit({ items: open }, p, 1), kind + p);
  }
  const arrow = finish({ id: "p", kind: "Pfeil", ink, points: [[0, 0], [200, 0]] });
  assert.deepEqual(fragments(arrow, [100, 0], 10).map((x) => x.kind), ["Linie", "Pfeil"]);
  assert.deepEqual(fragments(arrow, [200, 0], 10).map((x) => x.kind), ["Linie"]);
});

test("Lernkarten lesen Tabellenzellen einschließlich senkrechter Striche", async () => {
  const { cardLines, cardText } = await import("./public/app/panels.js");
  const table = { kind: "Tabelle", value: "Alt | Wert", ink: {}, box: [[0, 0], [200, 40]] };
  assert.equal(cardText([table]), "Alt\tWert");
  const cells = { data: [[{ value: "A|B\nC" }, { value: "D\tE" }, { value: "F" }]] };
  assert.deepEqual(cardLines(cardText([{ ...table, cells }])), { cards: [{ front: "A|B C", back: "D E · F" }], rest: [] });
});

test("Nur eine passende Haftnotiz wächst mit dem Text nach unten", async () => {
  const { growNote } = await import("./public/app/tools.js");
  const card = { group: "a", kind: "Rechteck", fill: "FFE98A", box: [[10, 20], [170, 170]], extra: 7 };
  const before = { group: "a", kind: "Text", box: [[22, 32], [146, 28]] };
  const text = { ...before, box: [[22, 32], [146, 200]] };
  const [grown] = growNote([card, text], before, text);
  assert.deepEqual(grown, { ...card, box: [[10, 20], [170, 224]] });
  assert.equal(growNote([grown, before], text, before)[0], grown);
  for (const list of [[card, text, before], [{ ...card, angle: 1 }, text], [card, { ...text, sx: 2 }], [{ ...card, fill: null }, text]])
    assert.equal(growNote(list, before, list[1]), list);
  assert.equal(growNote([card, text], { ...before, box: [[0, 0], [20, 20]] }, text)[0], card);
});

test("A4 · Blattwechsel nach Mitte, Endlos und PDF-Ausrichtung", () => {
  const [w, h] = a4;
  const item = { box: [[0, h - 5], [10, 20]], locked: true, extra: 7 };
  const p = { paper: "A4 Hoch", sheets: 3, items: [item], extra: 1 };
  assert.deepEqual(paperBox(p), [0, 0, w, 3 * h]);
  const q = setPaper(p, "A4 Quer");
  assert.deepEqual(q.items[0], { ...item, box: [[0, w - 5], [10, 20]] });
  assert.equal(q.extra, 1);
  assert.equal(q.sheets, 3);
  const free = setPaper(p, "Endlos");
  assert.ok(!("sheets" in free));
  assert.equal(setPaper(free, p.paper).sheets, 2);
  assert.equal(setPaper({ ...free, items: [{ box: [[0, 0], [5, 200 * h]] }] }, p.paper).sheets, 100);
  assert.ok(!("sheets" in setPaper({ ...free, items: [] }, p.paper)));
  assert.deepEqual(versioned({ v: 3, page: { sheets: 1, extra: 1 } }), { v: 1, page: { extra: 1 } });
  assert.equal(majorityLandscape([true, false, false]), false);
  assert.equal(majorityLandscape([true, false]), true);
  assert.equal(majorityLandscape([false, true]), false);
});
