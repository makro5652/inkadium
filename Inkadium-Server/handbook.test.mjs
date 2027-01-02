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
