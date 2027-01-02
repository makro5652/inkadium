import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { change, combine, entries, lock, setOwn, stop } from "./public/app/store.js";

test("Hilfe · identische Kapitel auf Mac, iPad und Web", () => {
  const read = (name) => JSON.parse(readFileSync(new URL(name, import.meta.url), "utf8"));
  const topics = read("./public/app/guide.json");
  assert.deepEqual(topics, read("../Inkadium/Beigaben/guide.json"));
  assert.equal(new Set(topics.map((t) => t.title)).size, topics.length);
  for (const t of topics) assert.ok(t.group && t.title && t.body.length > 60);
  for (const group of ["Start", "Zeichnen", "Kurse", "Korrektur", "Präsentieren", "Sichern", "Verwaltung"])
    assert.ok(topics.some((t) => t.group === group));
});

test("Speichern ohne verfügbare Datenbank meldet Fehler", async () => {
  await assert.rejects(setOwn("versions", []), /nicht gesichert/);
});

test("Abgleich · getrennte Änderungen vereinen, gleichzeitige Änderung als Konflikt markieren", () => {
  const page = (items) => ({ v: 1, page: { id: "seite", items } });
  const a = { id: "a", value: "alt" }, b = { id: "b", value: "neu" };
  const base = page([a]), local = page([{...a, value: "lokal"}]);
  const merged = combine(base, local, page([a,b]), "page");
  assert.equal(merged.clash, false);
  assert.deepEqual(merged.body.page.items, [...local.page.items, b]);
  const remote = page([{...a, value:"server"}]);
  const conflict = combine(base, local, remote, "page");
  assert.ok(conflict.clash);
  assert.deepEqual(conflict.body, remote);
  assert.equal(local.page.items[0].value, "lokal");
});

test("Abgleich · Nach einem Papierwechsel landet nichts außerhalb des Blatts", () => {
  const paged = (paper, y) => ({ v: 1, page: { id: "s", paper, items: y == null ? [] : [{ id: "a", kind: "Rechteck", box: [[10, y], [50, 20]], points: [] }] } });
  const empty = paged("A4 Hoch");
  const turnedThere = [paged("A4 Hoch", 750), paged("A4 Quer")];
  // Without a common origin the paper of the server counts, so only the second pair leaves something outside.
  for (const [from, [mine, theirs]] of [[empty, [paged("A4 Quer"), paged("A4 Hoch", 750)]], [empty, turnedThere], [undefined, turnedThere]])
    assert.deepEqual(combine(from, mine, theirs, "page"), { body: theirs, clash: true });
  const fine = combine(empty, paged("A4 Quer"), paged("A4 Hoch", 100), "page");
  assert.deepEqual([fine.clash, fine.body.page.paper, fine.body.page.items.length], [false, "A4 Quer", 1]);
});

// The same cases in Sync.swift and CoreTest.kt.
test("Abgleich · Ausgeblendetes wird durch den Abgleich nie sichtbar", () => {
  const page = (layer, off, items = [{ id: "1", layer }, { id: "2", layer }]) => ({ v: 4, page: { id: "s", paper: "A4 Hoch", items, off, layers: [{ name: layer }] } });
  const seen = (p) => p.items.filter((t) => !t.hidden && !(p.off ?? []).includes(t.layer)).map((t) => t.id);
  const base = page("X", []), hid = page("X", ["X"]), renamed = page("Y", []);
  // Hidden here and renamed there, in both orders, with and without a common origin.
  for (const pair of [[hid, renamed], [renamed, hid]])
    for (const from of [base, undefined]) assert.deepEqual(seen(combine(from, ...pair, "page").body.page), []);
  // Moved to a layer with other things: only what was hidden stays hidden.
  const more = (layer, off) => page("X", off, [{ id: "1", layer }, { id: "3", layer: "Z" }]);
  for (const pair of [[more("X", ["X"]), more("Z", [])], [more("Z", []), more("X", ["X"])]])
    assert.deepEqual(seen(combine(more("X", []), ...pair, "page").body.page), ["3"]);
  // One object hidden here, changed there. And the server version that stays because of the paper.
  const one = (paper, extra) => page("X", [], [{ id: "1", layer: "X", kind: "Rechteck", box: [[10, 750], [50, 20]], points: [], ...extra }]);
  const turned = { ...one("A4 Quer"), page: { ...one().page, paper: "A4 Quer", items: [] } };
  for (const pair of [[one("", { hidden: true }), one("", { value: "neu" })], [one("", { value: "neu" }), one("", { hidden: true })]])
    assert.deepEqual(seen(combine(one(), ...pair, "page").body.page), []);
  const onlyHidden = { ...turned, page: { ...turned.page, off: ["X"] } };
  assert.deepEqual(seen(combine(one(), onlyHidden, one(), "page").body.page), []);
  // Shown again in one place and untouched in the other: that still counts.
  assert.deepEqual(seen(combine(hid, page("X", []), hid, "page").body.page), ["1", "2"]);
});

test("Abgleich · Blattzahl hat Vorrang vor Unterseite", () => {
  const base = { v: 1, page: { items: [] } };
  const local = { v: 3, page: { items: [], sheets: 4, extra: 7 } };
  const remote = { v: 2, page: { items: [], parent: "oben" } };
  const merged = combine(base, local, remote, "page").body;
  assert.deepEqual(merged, { v: 3, page: { ...local.page, parent: "oben" } });
  assert.deepEqual(combine(merged, remote, merged, "page").body, remote);
  assert.equal(combine(base, local, { ...remote, v: 5 }, "page").body.v, 5);
  entries.set("test", { body: merged });
  assert.equal(lock("test"), null);
  entries.set("test", { body: { ...merged, v: 4 } });
  assert.equal(lock("test"), null);
  entries.set("test", { body: { ...merged, v: 5 } });
  assert.ok(lock("test"));
  entries.delete("test");
});

test("Abgleich · Verborgenes bleibt verborgen, Umbenennen gegen Ändern gibt eine Kopie", () => {
  const off = (...x) => combine(...x.map((off) => ({ v: 1, page: { id: "s", items: [], off } })), "page").body.page.off ?? [];
  assert.deepEqual([off([], ["A"], ["B"]), off(["A", "B"], ["B"], ["A"]), off(undefined, ["A"], ["B"])], [["B", "A"], [], ["B", "A"]]);
  const page = (style, off = []) => ({ v: 4, page: { id: "s", items: [{ id: "1", layer: style.name }], off, layers: [style] } });
  const clash = (...x) => combine(...x, "page").clash, a = page({ name: "A" }), c = page({ name: "C" });
  assert.deepEqual([clash(a, c, page({ name: "A", opacity: 0 })), clash(a, page({ name: "A" }, ["A"]), c), clash(a, c, a)], [true, true, false]);
});

test("Rückmeldung · zwei Fassungen und zwei Fenster", async () => {
  const keep = globalThis.localStorage, data = {};
  globalThis.localStorage = Object.assign(Object.create({
    getItem: (k) => data[k] ?? null, setItem: (k, v) => { data[k] = v; globalThis.localStorage[k] = v; },
    removeItem: (k) => { delete data[k]; delete globalThis.localStorage[k]; },
  }));
  try {
    const { feedbackDraft, sendDrafts, unsent } = await import("./public/app/course-tools.js");
    const key = "inkadium:feedback:u:1", put = (text, rev) => localStorage.setItem(key, JSON.stringify({ text, points: "", rev }));
    const open = (rev, send) => {
      const text = { value: "" }, p = {};
      return { text, draft: feedbackDraft({ user: "u", job: { id: "1" }, draft: { text: "Server", points: null, rev }, legacy: "x", text, status: {}, clash: { querySelector: () => p }, send, fetch: async () => null }) };
    };
    // Left without choosing: the old number stays, so the server refuses it.
    put("Meine", 1);
    const first = open(2, async () => assert.fail("nicht senden"));
    assert.ok(first.draft.conflict());
    let sent;
    await sendDrafts("u", null, async (d) => { sent = d.rev; throw Object.assign(Error(), { status: 409 }); });
    assert.deepEqual([sent, unsent("u", "1")], [1, true]);
    first.draft.choose(false);
    first.draft.clear();
    // Another window writes while this one sends.
    const second = open(2, async () => { put("Fenster B", 2); return { rev: 3, updated: 1 }; });
    second.text.value = "Fenster A";
    second.text.oninput();
    assert.ok(await second.draft.flush());
    assert.equal(JSON.parse(data[key]).text, "Fenster B");
  } finally { globalThis.localStorage = keep; }
});

test("Abgleich · Ebenen: Reihenfolge, Stile von beiden Seiten, neuere Fassungen", async () => {
  const t = (id, layer) => ({ id, ...(layer ? { layer } : {}) }), ids = (b) => b.page.items.map((x) => x.id).join("");
  const page = (items, layers) => ({ v: layers ? 4 : 1, page: { id: "s", items, ...(layers ? { layers } : {}) } });
  const merge = (...x) => combine(...x, "page");
  // Layers came there, a new object here: it lands in its layer, not at the end.
  const base = page([t("a", "A"), t("b", "B")]), there = page([t("b", "B"), t("a", "A")], [{ name: "B" }, { name: "A", opacity: 0.5, neu: 1 }]);
  const r = merge(base, page([t("a", "A"), t("b", "B"), t("c", "B")]), there);
  assert.deepEqual([r.clash, r.body.v, ids(r.body), r.body.page.layers], [false, 4, "bca", there.page.layers]);
  assert.equal(ids(merge(base, there, page([t("a", "A"), t("b", "B"), t("c", "B"), t("d")])).body), "bcad", "ohne Platz in der Liste obenauf");
  // Both changed layers: every property survives, the order of the one who moved them too.
  const old = page([t("a", "A"), t("b", "B")], [{ name: "A" }, { name: "B" }, { name: "Alt" }]);
  const both = merge(old, page([t("b", "B"), t("a", "A")], [{ name: "B" }, { name: "A", locked: true }, { name: "Alt" }]), page([t("a", "A"), t("b", "B")], [{ name: "A", opacity: 0.5 }, { name: "B" }, { name: "Neu" }])).body;
  assert.deepEqual(both.page.layers, [{ name: "A", opacity: 0.5, locked: true }, { name: "B" }, { name: "Neu" }]);
  const moved = merge(old, page([t("b", "B"), t("a", "A")], [{ name: "B" }, { name: "A" }, { name: "Alt" }]), page([t("a", "A"), t("b", "B")], [{ name: "A", opacity: 0.5 }, { name: "B" }, { name: "Alt" }])).body;
  assert.deepEqual([moved.page.layers.map((l) => l.name), moved.page.layers[1].opacity, ids(moved)], [["B", "A", "Alt"], 0.5, "ba"]);
  // Changing and undoing keep what nobody here knows. Newer pages stay as they are.
  entries.set("s", { id: "s", book: "h", kind: "page", rev: 1, base: there, body: there, files: [] });
  change("h", [["s", "page", { ...there, page: { ...there.page, items: [...there.page.items, t("n", "B")] } }]]);
  assert.deepEqual([entries.get("s").body.v, ids(entries.get("s").body), entries.get("s").body.page.layers], [4, "bna", there.page.layers]);
  const newer = { ...there, v: 5 };
  entries.get("s").body = newer;
  change("h", [["s", "page", base]]);
  assert.equal(entries.get("s").body, newer);
  entries.delete("s");
  await stop();
});
