// Staying signed in, the offline copy and what the Android app needs.
import { app } from "./server.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";

async function world(t) {
  const directory = mkdtempSync(tmpdir() + "/nw-offline-"), password = "nur-ein-test-1";
  const srv = await app({ directory, admin: "admin", password, local: true });
  await new Promise((ok) => srv.listen(0, "127.0.0.1", ok));
  t.after(async () => {
    srv.closeAllConnections();
    await new Promise((ok) => srv.close(ok));
    rmSync(directory, { recursive: true });
  });
  const url = "http://127.0.0.1:" + srv.address().port;
  // A browser that forgets a cookie once its time is over.
  function client() {
    const jar = new Map(), lines = new Map();
    const call = async (op, data = {}, status = 200) => {
      const r = await fetch(url + "/api", {
        method: "POST",
        headers: { "X-Inkadium": "1", "Content-Type": "application/json", cookie: [...jar].map((x) => x.join("=")).join("; ") },
        body: JSON.stringify({ op, api: 2, ...data }),
      });
      const v = await r.json();
      assert.equal(r.status, status, op + " " + JSON.stringify(v));
      for (const x of r.headers.getSetCookie()) {
        const [name, value] = x.split(";")[0].split("=");
        lines.set(name, x);
        if (/Max-Age=0\b/.test(x)) jar.delete(name);
        else jar.set(name, value);
      }
      return v;
    };
    return Object.assign(call, { jar, lines });
  }
  return { url, client, password };
}

test("Angemeldet bleiben", async (t) => {
  const { client, password } = await world(t);
  const a = client(), plain = client(), login = { login: "admin", password };
  await plain("login", login);
  assert.ok(!plain.jar.has("nwk"), "Ohne Haken bleibt nichts zurück");
  plain.jar.delete("nw");
  await plain("resume", {}, 401);

  await a("login", { ...login, keep: "Android · App" });
  assert.match(a.lines.get("nwk"), /HttpOnly/);
  assert.match(a.lines.get("nwk"), /SameSite=Strict/);
  assert.equal((await a("devices")).devices[0].name, "Android · App");
  // Twelve hours later.
  a.jar.delete("nw");
  await a("me", {}, 401);
  assert.equal((await a("resume")).user.login, "admin");
  await a("me");
  // A wrong access in the call is not replaced by the cookie.
  await a("resume", { token: "0".repeat(64) }, 401);

  // A new password ends every other access, not this one.
  const other = client();
  await other("login", { ...login, keep: "Browser" });
  await a("password", { current: password, password: password + "!" });
  a.jar.delete("nw");
  await a("resume");
  await other("resume", {}, 401);

  // Signing out ends it on the server too.
  const old = a.jar.get("nwk");
  await a("logout");
  assert.ok(!a.jar.has("nwk"));
  const thief = client();
  thief.jar.set("nwk", old);
  await thief("resume", {}, 401);

  // Somebody else signs in without the tick: the first person does not come back.
  await a("login", { login: "admin", password: password + "!", keep: "Browser" });
  const first = a.jar.get("nwk");
  await a("login", { login: "admin", password: password + "!" });
  assert.ok(!a.jar.has("nwk"));
  thief.jar.set("nwk", first);
  await thief("resume", {}, 401);
  await a("login", { login: "admin", password: password + "!", keep: "" });
  await a("login", { login: "admin", password: password + "!", keep: 5 }, 400);
});

test("Offline-Kopie, Manifest und Android-Verknüpfung", async (t) => {
  const { url } = await world(t);
  const get = async (path, type) => {
    const r = await fetch(url + path);
    assert.equal(r.status, 200, path);
    if (type) assert.match(r.headers.get("content-type"), type);
    return r;
  };
  const worker = await (await get("/sw.js", /javascript/)).text();
  const files = JSON.parse(worker.match(/files = (\[.*?\]);/)[1]);
  for (const need of ["/", "/app/", "/app/app.js", "/app/session.js", "/app/store.js", "/pdf.mjs", "/pdf.worker.mjs"]) assert.ok(files.includes(need), need);
  // One missing file would keep the whole copy from being made.
  for (const f of files) await get(f);
  assert.ok(!files.some((f) => /^\/(api|blob|view|verwaltung|konto)/.test(f)));
  const manifest = await (await get("/app/manifest.webmanifest", /manifest\+json/)).json();
  for (const { src } of manifest.icons) await get(src, /png/);
  const [link] = await (await get("/.well-known/assetlinks.json", /json/)).json();
  assert.equal(link.target.package_name, "de.inkadium.app");
  assert.match(link.target.sha256_cert_fingerprints[0], /^([0-9A-F]{2}:){31}[0-9A-F]{2}$/);
});
