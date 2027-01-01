import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { tmpdir } from "node:os";
import { app } from "./server.mjs";
import { daily } from "./daily.mjs";

test("daily copies are complete, hold no access and only the newest stay", async (t) => {
  const directory = mkdtempSync(tmpdir() + "/nw-tag-");
  const srv = await app({ directory, admin: "admin", password: "nur-ein-test-1", local: true });
  await new Promise((ok) => srv.listen(0, "127.0.0.1", ok));
  t.after(async () => { srv.closeAllConnections(); await new Promise((ok) => srv.close(ok)); rmSync(directory, { recursive: true }); });
  const url = "http://127.0.0.1:" + srv.address().port + "/api";
  let cookie = "";
  const call = async (op, data = {}) => {
    const r = await fetch(url, { method: "POST", headers: { "X-Inkadium": "1", "Content-Type": "application/json", cookie }, body: JSON.stringify({ op, api: 2, ...data }) });
    if (r.headers.getSetCookie().length) cookie = r.headers.getSetCookie().map((c) => c.split(";")[0]).join("; ");
    return { status: r.status, ...(await r.json()) };
  };
  assert.notEqual((await call("operatorBackup")).status, 200, "nobody without an account");
  await call("login", { login: "admin", password: "nur-ein-test-1" });
  assert.equal((await call("operatorOverview")).backup.last, null);
  await call("createCourse", { title: "Sicherungskurs" });
  // Two at once share one copy.
  const both = await Promise.all([call("operatorBackup"), call("operatorBackup")]);
  assert.deepEqual(both.map((r) => r.status), [200, 200]);
  const root = directory + "/sicherungen", files = readdirSync(root);
  assert.equal(files.length, 1);
  assert.equal(statSync(root + "/" + files[0]).mode & 0o777, 0o600);
  const db = new DatabaseSync(root + "/" + files[0], { readOnly: true });
  assert.equal(db.prepare("select title from courses").get().title, "Sicherungskurs");
  assert.equal(db.prepare("select count(*) as n from sessions").get().n, 0);
  assert.ok(db.prepare("select count(*) as n from users").get().n > 0);
  db.close();
  assert.ok((await call("operatorOverview")).backup.last.size > 0);
  assert.equal((await call("courses")).status, 200, "the running session goes on");

  let now = Date.now() + 1000;
  const d = daily({ directory, keep: 3, clock: () => now });
  assert.equal(d.due(), false);
  for (let i = 0; i < 4; i++) { now += 86400e3; assert.ok(d.due()); await d.make(); }
  assert.equal(d.state().count, 3);
  assert.ok(!readdirSync(root).includes(files[0]));
  // Without room nothing is written and the old copies stay.
  writeFileSync(root + "/fremd.txt", "bleibt");
  const full = daily({ directory, free: () => 1000 });
  await full.make();
  assert.match(full.state().error, /Speicherplatz/);
  assert.equal(readdirSync(root).length, 4);
});
test("the image gets every module the server needs", () => {
  const read = (f) => readFileSync(new URL(f, import.meta.url), "utf8");
  const need = new Set(["server.mjs", "backup.mjs"]);
  for (const f of need) for (const m of read(f).matchAll(/["']\.\/([a-z]+\.mjs)["']/g)) need.add(m[1]);
  const docker = read("Dockerfile"), ignore = read(".dockerignore");
  for (const f of need) {
    assert.ok(docker.includes(f), f + " fehlt im Dockerfile");
    assert.ok(ignore.includes("!" + f), f + " fehlt in .dockerignore");
  }
});

test("Sicherung wiederholt Platzfehler und entfernt auch Passwortlinks, sofern vorhanden", async (t) => {
  const directory = mkdtempSync(tmpdir() + "/nw-tag-");
  t.after(() => rmSync(directory, { recursive: true }));
  const db = new DatabaseSync(directory + "/kurse.sqlite");
  t.after(() => db.close());
  for (const table of ["sessions", "devices", "tokens", "sync_guests"]) db.exec(`CREATE TABLE ${table}(key TEXT)`);
  let free = 0;
  const d = daily({ directory, free: () => free });
  const first = d.make();
  assert.equal(d.make(), first);
  await first;
  assert.match(d.state().error, /Speicherplatz/);
  free = Infinity;
  await d.make();
  assert.equal(d.state().count, 1);
  assert.equal(d.state().error, "");
  db.exec("CREATE TABLE mail_tokens(key TEXT); INSERT INTO mail_tokens VALUES('link')");
  await d.make();
  assert.equal(d.state().error, "");
  const root = directory + "/sicherungen/";
  const copy = new DatabaseSync(root + readdirSync(root).sort().at(-1), { readOnly: true });
  assert.equal(copy.prepare("SELECT count(*) AS n FROM mail_tokens").get().n, 0);
  assert.equal(db.prepare("SELECT count(*) AS n FROM mail_tokens").get().n, 1);
  copy.close();
});

test("Fehler beim Lesen und Aufräumen bleiben im Sicherungszustand", async (t) => {
  const directory = mkdtempSync(tmpdir() + "/nw-tag-");
  t.after(() => rmSync(directory, { recursive: true }));
  writeFileSync(directory + "/sicherungen", "kein Ordner");
  const d = daily({ directory });
  assert.equal(d.due(), false);
  assert.equal(d.state().last, null);
  await d.make();
  assert.ok(d.state().error);
});
