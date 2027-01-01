// Limits and headers that protect the server and its accounts.
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { app } from "./server.mjs";
import { visitor } from "./checks.mjs";

async function start(t, more = {}) {
  const directory = mkdtempSync(join(tmpdir(), "inkadium-")), password = randomUUID(), origin = "https://kurse.example.org";
  const srv = await app({ directory, admin: "admin", password, origin, ...more });
  await new Promise((ok) => srv.listen(0, "127.0.0.1", ok));
  t.after(async () => {
    srv.closeAllConnections();
    await new Promise((ok) => srv.close(ok));
    rmSync(directory, { recursive: true, force: true });
  });
  const url = "http://127.0.0.1:" + srv.address().port;
  const client = () => {
    let cookie = "";
    return async (op, args = {}) => {
      const r = await fetch(url + "/api", {
        method: "POST", headers: { "Content-Type": "application/json", "X-Inkadium": "1", cookie }, body: JSON.stringify({ api: 2, op, ...args }),
      });
      const set = r.headers.getSetCookie().map((c) => c.split(";")[0]);
      if (set.length) cookie = set.join("; ");
      return { status: r.status, ...(await r.json()) };
    };
  };
  return { url, password, client };
}

test("Große Anfragen nur mit Anmeldung", async (t) => {
  const { client, password } = await start(t), stranger = client(), admin = client(), pad = "x".repeat(2 ** 21);
  assert.equal((await stranger("site", { pad })).status, 401);
  assert.equal((await stranger("site")).status, 200);
  await admin("login", { login: "admin", password });
  assert.equal((await admin("me", { pad })).status, 200);
});
test("Passwort ändern lässt sich nicht durchprobieren", async (t) => {
  const { client, password } = await start(t), admin = client();
  await admin("login", { login: "admin", password });
  for (let i = 0; i < 10; i++) assert.equal((await admin("password", { current: "falsch-falsch-" + i, password: randomUUID() })).status, 403);
  assert.equal((await admin("password", { current: password, password: randomUUID() })).status, 429);
});
test("Ein IPv6-Anschluss zählt als eine Adresse", () => {
  const from = (ip) => visitor({ headers: { "x-forwarded-for": ip }, socket: {} });
  assert.equal(from("2001:db8:1:2::1"), from("2001:db8:1:2:aaaa:bbbb:cccc:dddd"));
  assert.notEqual(from("2001:db8:1:2::1"), from("2001:db8:1:3::1"));
  assert.equal(from("2001:db8::1"), from("2001:0db8:0:0:5::"));
  assert.equal(from("198.51.100.7"), "198.51.100.7");
  assert.notEqual(from("::ffff:198.51.100.7"), from("::ffff:198.51.100.8"));
});
test("Der Browser bleibt bei HTTPS", async (t) => {
  const { url } = await start(t);
  assert.match((await fetch(url + "/")).headers.get("strict-transport-security") ?? "", /max-age=\d{8}/);
});
test("Schülerarbeiten zählen zum Speicher", async (t) => {
  const { client, password } = await start(t, { quota: 1 }), admin = client(), pupil = client(), next = randomUUID();
  await admin("login", { login: "admin", password });
  await admin("createUser", { login: "anna", name: "Anna", role: "student", password });
  const { users } = await admin("users"), { id: course } = await admin("createCourse", { title: "9b" });
  await admin("member", { course, user: users.find((u) => u.login === "anna").id, add: true });
  await pupil("login", { login: "anna", password });
  await pupil("password", { current: password, password: next });
  const { nodes } = await pupil("course", { course }), parent = nodes.find((n) => n.kind === "section").id;
  const page = await pupil("createNode", { course, parent, kind: "page", title: "Notiz" });
  const work = (size) => [{ answer: "", texts: Array.from({ length: size }, () => ({ x: 0, y: 0, text: "x".repeat(3000), color: "#000000", size: 12 })), strokes: [] }];
  const saved = await pupil("save", { id: page.id, rev: 0, content: work(100) });
  assert.equal(saved.status, 200);
  assert.equal((await pupil("save", { id: page.id, rev: saved.rev, content: work(500) })).status, 402);
  assert.equal((await pupil("save", { id: page.id, rev: saved.rev, content: work(50), submit: true })).status, 200);
});
