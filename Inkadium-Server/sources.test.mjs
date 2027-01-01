import { app } from "./server.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { existsSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { DatabaseSync } from "node:sqlite";

const digest = (x) => createHash("sha256").update(x).digest("hex");

test("Originale der Kursseiten · jede Lehrkraft des Kurses, jedes Gerät, keine Lernenden", async (t) => {
  const directory = mkdtempSync(tmpdir() + "/nw-source-"), password = randomUUID();
  const srv = await app({ directory, admin: "admin", password, local: true });
  await new Promise((ok) => srv.listen(0, "127.0.0.1", ok));
  t.after(async () => {
    srv.closeAllConnections();
    await new Promise((ok) => srv.close(ok));
    rmSync(directory, { recursive: true });
  });
  const url = "http://127.0.0.1:" + srv.address().port;
  const client = () => {
    const jar = new Map();
    const headers = (more) => ({ "X-Inkadium": "1", cookie: [...jar].map((x) => x.join("=")).join("; "), ...more });
    const c = async (op, data = {}, status = 200) => {
      const r = await fetch(url + "/api", { method: "POST", headers: headers({ "Content-Type": "application/json" }), body: JSON.stringify({ op, api: 2, ...data }) });
      const v = await r.json();
      assert.equal(r.status, status, op + " " + JSON.stringify(v));
      for (const x of r.headers.getSetCookie()) jar.set(...x.split(";")[0].split("="));
      return v;
    };
    c.send = async (body) => {
      const hash = digest(body);
      const r = await fetch(`${url}/blob?hash=${hash}&offset=0&size=${body.length}`, { method: "POST", headers: headers(), body });
      assert.equal(r.status, 200);
      return hash;
    };
    c.file = async (hash, node) => (await fetch(`${url}/blob?hash=${hash}${node ? "&node=" + node : ""}`, { headers: headers() })).status;
    return c;
  };
  const admin = client();
  await admin("login", { login: "admin", password });
  const person = async (login, role) => {
    const first = randomUUID(), c = client();
    await admin("createUser", { login, name: login, role, password: first });
    await c("login", { login, password: first });
    await c("password", { current: first, password: randomUUID() });
    c.id = (await admin("users")).users.find((u) => u.login === login).id;
    return c;
  };
  const [teacher, mate, stranger, anna] = [await person("kraft", "teacher"), await person("mit", "teacher"), await person("fremd", "teacher"), await person("anna", "student")];
  const course = (await teacher("createCourse", { title: "Bio" })).id;
  await teacher("member", { course, user: anna.id, add: true });
  await teacher("coTeacher", { course, user: mate.id, add: true });

  const shared = await teacher.send(randomBytes(3000)), secret = await teacher.send(randomBytes(2000));
  const pages = [{ title: "Zelle" }], f = (hash) => ({ name: hash.slice(0, 8) + ".png", hash });
  const target = (await teacher("createNode", { course, area: "library", kind: "page", title: "Ziel", pages })).id;
  const source = { body: `{"link":"${target.toUpperCase()}"}`, files: [f(shared)], own: { body: "ganz", files: [f(secret)] } };
  const id = (await teacher("createNode", { course, area: "library", kind: "page", title: "Zelle", pages, source })).id;
  const row = async (who, node = id) => (await who("course", { course })).nodes.find((n) => n.id === node);

  // The author gets everything back, others not what is private.
  assert.equal((await row(teacher)).editable, true);
  assert.equal((await row(teacher, target)).editable, false);
  assert.deepEqual((await teacher("source", { id })).own, { body: "ganz", files: [f(secret)], current: true });
  const seen = await mate("source", { id });
  assert.deepEqual([seen.body, seen.files, seen.own], [source.body, [f(shared)], null]);
  assert.deepEqual([await mate.file(shared, id), await mate.file(secret, id), await mate.file(shared)], [200, 404, 404]);

  // Students neither learn of it nor get it.
  assert.ok(!("editable" in (await row(anna))));
  for (const who of [anna, stranger]) {
    for (const op of ["source", "sourceFiles"]) await who(op, { id }, 403);
    await who("putSource", { id, rev: 1, source }, 403);
    await who("putPage", { id, rev: 1, title: "x", pages, source }, 403);
    assert.notEqual(await who.file(shared, id), 200);
  }
  assert.ok(!JSON.stringify(await anna("page", { id })).includes(target.toUpperCase()));

  // A file nobody sent cannot be claimed by its name.
  await mate("putPage", { id, rev: 1, title: "x", pages, source: { body: "b", files: [f(shared), f(secret)] } }, 409);
  assert.equal((await row(teacher)).rev, 1);

  // The other teacher writes. Nobody overwrites something newer, the private part stays with its author.
  const added = await mate.send(randomBytes(1000));
  await mate("putPage", { id, rev: 1, title: "Zelle 2", pages, source: { body: "neu", files: [f(shared), f(added)] } });
  await teacher("putPage", { id, rev: 1, title: "alt", pages, source }, 409);
  const back = await teacher("source", { id });
  assert.deepEqual([back.rev, back.body, back.own.body, back.own.current], [2, "neu", "ganz", false]);
  assert.equal(await teacher.file(added), 200, "Dateien gehören zum Kurs");

  // An older app sends only the picture. The original from before no longer fits.
  await teacher("putPage", { id, rev: 2, title: "Zelle 3", pages });
  assert.equal((await row(teacher)).editable, false);
  await teacher("source", { id }, 404);
  const before = await row(anna);
  await teacher("putSource", { id, rev: 2, source }, 409);
  await teacher("putSource", { id, rev: 3, source });
  await mate("putSource", { id, rev: 3, source: { body: "anders", files: [] } }, 409);
  assert.deepEqual(await row(anna), before, "Für die Klasse ändert sich nichts");
  assert.equal((await row(teacher)).editable, true);

  // A copied course can be edited, links lead to the copies.
  const copy = (await mate("copyCourse", { course, title: "Bio neu" })).id;
  const nodes = (await mate("course", { course: copy })).nodes;
  const twin = nodes.find((n) => n.title === "Zelle 3"), goal = nodes.find((n) => n.title === "Ziel");
  assert.equal(twin.editable, true);
  const made = await mate("source", { id: twin.id });
  assert.deepEqual([made.body, made.own], [`{"link":"${goal.id.toUpperCase()}"}`, null]);
  assert.equal(await mate.file(shared, twin.id), 200);

  // Tidying up keeps what pages need. Files move on with the course when its owner leaves.
  const db = new DatabaseSync(directory + "/kurse.sqlite");
  db.exec("PRAGMA busy_timeout=2000; update sync_blobs set added=0");
  db.close();
  await teacher("bookOff", { book: randomUUID() });
  assert.deepEqual([await teacher.file(shared), await teacher.file(secret)], [200, 200]);
  await admin("deleteUser", { user: teacher.id });
  assert.ok(!existsSync(directory + "/medien/" + teacher.id));
  assert.equal(await mate.file(shared, id), 200);
  assert.equal((await mate("source", { id })).own, null);

  // No room: nothing changes, the app can still send the picture alone.
  const users = new DatabaseSync(directory + "/kurse.sqlite");
  users.exec("PRAGMA busy_timeout=2000");
  const holder = users.prepare("select holder from licenses limit 1").get()?.holder;
  users.prepare("update licenses set custom='{\"storage\":10}' where holder=?").run(holder);
  users.close();
  await mate("putPage", { id, rev: 3, title: "voll", pages, source: { body: "x".repeat(50), files: [] } }, 402);
  await mate("putPage", { id, rev: 3, title: "voll", pages });
  // Taken out of the course, the access ends at once.
  await admin("coTeacher", { course, user: mate.id, add: false });
  await mate("source", { id }, 403);
});
