import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { combine, entries, lock, setOwn } from "./public/app/store.js";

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
  assert.equal(combine(base, local, { ...remote, v: 4 }, "page").body.v, 4);
  entries.set("test", { body: merged });
  assert.equal(lock("test"), null);
  entries.set("test", { body: { ...merged, v: 4 } });
  assert.ok(lock("test"));
  entries.delete("test");
});
