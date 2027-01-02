// Rubric and anonymous show in a hidden Firefox.
import { browser, missing } from "./browser-helpers.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";

test("Bewertungsraster und anonym zeigen im Browser", { skip: missing }, async (t) => {
  const { password, person, enter, cmd, errors } = await browser(t);
  const admin = await person("admin");
  await admin.fill("login", { login: "admin", password });
  for (const [login, name, role] of [["lehrer", "Frau Beispiel", "teacher"], ["anna", "Anna Muster", "student"]])
    await admin.call("createUser", { login, name, role, password });
  const users = (await admin.call("users")).users, id = (login) => users.find((u) => u.login === login).id;
  const teacher = await enter("lehrer");
  const { id: course } = await teacher.call("createCourse", { title: "Chemie" });
  await admin.call("member", { course, users: [id("anna")], add: true });
  const sheet = (await teacher.call("createNode", { course, area: "library", kind: "page", title: "Versuch", pages: [{ title: "Versuch" }] })).id;
  await teacher.call("distribute", { id: sheet, all: true, section: "Allgemein" });
  const anna = await enter("anna");
  const work = (await anna.call("course", { course })).nodes.find((n) => n.kind === "page" && n.owner);
  await anna.call("save", { id: work.id, rev: work.rev, submit: true, content: [{ answer: "Es schäumt", strokes: [{ color: "#000000", width: 6, points: [[0.2, 0.3], [0.7, 0.5]] }], texts: [] }] });
  const set = (p, selector, value) =>
    p.js(`(()=>{const i=document.querySelector(${JSON.stringify(selector)});i.value=${JSON.stringify(value)};i.dispatchEvent(new Event('input',{bubbles:true}))})()`);

  // The rubric, kept as a template too.
  await teacher.open("#" + course);
  await teacher.see("1 Abgabe zu korrigieren");
  await teacher.press("Raster …", "#view");
  await teacher.until("document.querySelector('dialog [name=lines]')");
  await set(teacher, "dialog [name=lines]", "Beobachtung 3\nDeutung 4");
  await set(teacher, "dialog [name=save]", "Protokoll");
  await teacher.press("Speichern", "dialog");
  await teacher.until("!document.querySelector('dialog')");
  await teacher.idle();
  assert.equal((await teacher.call("rubricTemplates")).templates.length, 1);
  await teacher.press("Korrigieren", "#view");
  await teacher.until("document.querySelector('#grid')");
  assert.ok(await teacher.js("!document.querySelector('#points')"));
  await teacher.shot("raster");
  await set(teacher, "#grid [data-points]", "2,5");
  await set(teacher, "#grid [data-comment]", "Genau beschrieben");
  await teacher.see("2,5 von 7", "#grid");
  await teacher.see("Entwurf gespeichert", "#noteStatus");
  await teacher.js("window.oldPage=true; location.reload()");
  await teacher.until("!window.oldPage && !!document.querySelector('#grid [data-points]')");
  assert.equal(await teacher.js("document.querySelector('#grid [data-points]').value"), "2,5");
  await teacher.press("Zurückgeben");
  await teacher.see("fehlen noch Punkte", "#notice");

  // Anonymous: the preview, a cover, then the class tab with the picture only.
  // The own notebook is open as well. While the solution is shown, it sends no page at all.
  const book = crypto.randomUUID(), page = crypto.randomUUID();
  const item = { kind: "Rechteck", box: [[90, 90], [200, 100]], points: [], ink: { color: "000000", width: 2 }, value: "", asset: "", index: 1, locked: false };
  const { born } = await teacher.call("bookOn", { book, title: "Privat" });
  const push = (id, kind, body, files = []) => teacher.call("push", { book, born, entries: [{ id, kind, base: 0, files, body: JSON.stringify(body) }] });
  // A red picture on the server.
  const png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==";
  const bytes = Buffer.from(png, "base64"), hash = createHash("sha256").update(bytes).digest("hex");
  await teacher.call("blobs", { hashes: [hash] });
  assert.equal(await teacher.js(`fetch('/blob?hash=${hash}&offset=0&size=${bytes.length}',{method:'POST',headers:{'X-Inkadium':'1'},body:Uint8Array.from(atob('${png}'),c=>c.charCodeAt(0))}).then(r=>r.status)`), 200);
  await push(book, "node", { v: 1, node: { id: book.toUpperCase(), title: "Privat", kind: "Heft" } });
  const with_ = (more) => ({ ...item, id: crypto.randomUUID().toUpperCase(), hidden: false, ...more });
  await push(page, "page", { v: 4, page: { id: page.toUpperCase(), book: "", name: "Geheimer Titel", node: book.toUpperCase(), paper: "A4 Hoch", grid: "Blanko",
    layers: [{ name: "Notizen" }, { name: "Geheime Ebene" }], off: ["Geheime Ebene"],
    items: [with_({ note: "geheim" }), with_({ hidden: true }), with_({ layer: "Geheime Ebene" }), with_({ kind: "Bild", box: [[90, 250], [200, 200]], asset: "rot.png" }),
      with_({ role: "klebeband", fill: "0000FF", box: [[320, 260], [200, 150]], points: [[0, 0], [200, 0], [200, 150], [0, 150], [0, 0]] })] } }, [{ name: "rot.png", hash }]);
  await teacher.js("window.open('/app/', 'nb'); true");
  // The class tab is open with the live view before anything anonymous. It must not read any notebook.
  await cmd("script.addPreloadScript", { functionDeclaration: `() => { window.reads = []; const all = IDBObjectStore.prototype.getAll;
    IDBObjectStore.prototype.getAll = function (...a) { window.reads.push(this.name); return all.apply(this, a); };
    window.pictures = 0; const one = IDBObjectStore.prototype.get;
    IDBObjectStore.prototype.get = function (...a) { if (this.name === "files") window.pictures++; return one.apply(this, a); }; }` });
  await new Promise((ok) => setTimeout(ok, 1500));
  await teacher.js("window.open('/app/#klasse', 'notizwerk-klasse'); true");
  let tab;
  for (let i = 0; i < 100 && !tab; i++) {
    tab = (await cmd("browsingContext.getTree", {})).contexts.find((c) => c.url.endsWith("#klasse"));
    if (!tab) await new Promise((ok) => setTimeout(ok, 50));
  }
  assert.ok(tab, "Klassenfenster geöffnet");
  const there = async (expression) => (await cmd("script.evaluate", { expression, awaitPromise: true, target: { context: tab.context } })).result.value;
  const wait = async (expression) => {
    for (let i = 0; i < 150; i++) {
      if (await there(expression)) return;
      await new Promise((ok) => setTimeout(ok, 40));
    }
    assert.fail("Klassenfenster wartet auf " + expression + " · " + (await there(pixels)));
  };
  // Red, blue and painted pixels of the live view.
  const pixels = `(()=>{let r=0,b=0,o=0;for(const c of document.querySelectorAll('.stage canvas')){const d=c.getContext('2d').getImageData(0,0,c.width,c.height).data;for(let i=0;i<d.length;i+=4){if(d[i+3])o++;if(d[i]>200&&d[i+1]<60&&d[i+2]<60)r++;if(d[i+2]>200&&d[i]<60&&d[i+1]<60)b++}}return [r,b,o].join()})()`;
  const count = async (n) => Number((await there(pixels)).split(",")[n]);
  const until = async (check, what) => {
    for (let i = 0; i < 150; i++) {
      if (await check()) return;
      await new Promise((ok) => setTimeout(ok, 40));
    }
    assert.fail(what + " · " + (await there(pixels)));
  };
  await until(async () => (await count(0)) > 500 && (await count(1)) > 500, "Bild und Klebeband im Klassenfenster");
  assert.equal(await there("JSON.stringify(window.reads)"), "[]", "Kein Heftbestand im Klassentab");
  await teacher.press("Anonym zeigen …");
  await teacher.until("document.querySelector('dialog canvas')");
  await teacher.press("Kopfzeile abdecken", "dialog");
  assert.equal(await teacher.js("document.querySelector('dialog canvas').getContext('2d').getImageData(20,20,1,1).data[0]"), 34);
  await teacher.shot("anonym-vorschau");
  const reads = await there("window.pictures");
  await teacher.press("Der Klasse zeigen", "dialog");
  await wait("!!document.querySelector('img[alt^=Anonym]')?.src.startsWith('data:image/jpeg')");
  assert.equal(await there("document.title"), "Präsentationsmodus");
  await wait("document.querySelector('img[alt^=Anonym]').naturalWidth === 1600");
  assert.ok(!(await there("document.body.innerText")).includes("Anna"));
  await until(async () => (await count(2)) === 0, "Liveansicht ist geleert");
  const ask = `window.got ??= []; window.ear ??= new BroadcastChannel("notizwerk-${id("lehrer")}"); ear.onmessage = (e) => e.data.page && got.push(e.data); ear.postMessage({ hello: true }); true`;
  await new Promise((ok) => setTimeout(ok, 2500));
  await there(ask);
  await new Promise((ok) => setTimeout(ok, 700));
  assert.equal(await there("got.length"), 0, "Nichts von der eigenen Seite");
  // A fixed button, which press() does not find.
  await teacher.js("[...document.querySelectorAll('body > button')].find(b=>b.textContent==='Anonym zeigen beenden').click()");
  await wait("!document.querySelector('img[alt^=Anonym]')");
  await there(ask);
  await wait("got.length > 0");
  assert.ok(await there("got.every((m) => !('name' in m.page) && m.page.items.length === 3)"), "Nur Sichtbares, kein Titel");
  assert.ok(!/geheim/i.test(await there("JSON.stringify(got)")), "Keine versteckten Namen und Felder");
  // Back to live: picture and tape are there, and the tape opens by a tap in the class tab.
  await until(async () => (await count(0)) > 500 && (await count(1)) > 500, "Wieder live");
  assert.ok((await there("window.pictures")) > reads, "Bild nach dem Zeigen neu geladen, nicht aus dem Zwischenspeicher");
  const covered = await count(1);
  const at = JSON.parse(await there(`(()=>{const c=[...document.querySelectorAll('.stage canvas')][0],d=c.getContext('2d').getImageData(0,0,c.width,c.height).data;let x=0,y=0,n=0;for(let i=0;i<d.length;i+=4)if(d[i+2]>200&&d[i]<60&&d[i+1]<60){x+=i/4%c.width;y+=Math.floor(i/4/c.width);n++}const r=c.getBoundingClientRect();return JSON.stringify({x:Math.round(r.left+x/n*r.width/c.width),y:Math.round(r.top+y/n*r.height/c.height)})})()`));
  await cmd("browsingContext.activate", { context: tab.context });
  await cmd("input.performActions", { context: tab.context, actions: [{ type: "pointer", id: "t", actions: [{ type: "pointerMove", ...at }, { type: "pointerDown", button: 0 }, { type: "pointerUp", button: 0 }] }] });
  await until(async () => (await count(1)) < covered / 2, "Klebeband offen");
  await teacher.front();

  // Typed without a connection, then another teacher renames a criterion: nothing is taken over unasked.
  await teacher.js("window.real = window.fetch; window.fetch = (u, o) => o?.body?.includes('draftFeedback') ? Promise.reject(new TypeError('offline')) : real(u, o); true");
  await set(teacher, "#grid [data-comment]", "Nur offline notiert");
  await teacher.see("Offline", "#noteStatus");
  const before = [{ name: "Beobachtung", max: 3 }, { name: "Deutung", max: 4 }];
  await teacher.call("setRubric", { id: sheet, before, criteria: [{ name: "Beobachten", max: 3 }, before[1]] });
  await teacher.js("window.oldPage = true; location.reload()");
  await teacher.until("!window.oldPage && !!document.querySelector('#clash:not([hidden])')");
  await teacher.see("Nur offline notiert", "#clash");
  await new Promise((ok) => setTimeout(ok, 1500));
  assert.ok(await teacher.js("Object.values(localStorage).some((v) => v.includes('Nur offline notiert'))"), "Lokale Fassung bleibt");
  assert.equal((await teacher.call("page", { id: work.id })).draft.scores[0].comment, "Genau beschrieben");
  await teacher.press("Zurückgeben");
  await teacher.see("Nicht zurückgegeben", "#notice");
  // The lock is back after the failed return, and typing changes nothing on this device.
  assert.ok(await teacher.js("[...document.querySelectorAll('#grid [data-comment], textarea')].every((i) => i.readOnly)"), "Wieder gesperrt");
  await set(teacher, "#grid [data-comment]", "");
  assert.ok(await teacher.js("Object.values(localStorage).some((v) => v.includes('Nur offline notiert'))"), "Lokale Fassung bleibt nach der Rückgabe");
  await teacher.press("Ins aktuelle Raster übernehmen", "#clash");
  await teacher.see("Nur offline notiert", "#clash");
  await set(teacher, "#grid [data-points]", "2,5");
  await set(teacher, "#grid [data-comment]", "Genau beschrieben");

  await set(teacher, "#grid .criterion:nth-child(2) [data-points]", "4");
  await teacher.press("Zurückgeben");
  await teacher.see("Alle Abgaben dieser Aufgabe sind korrigiert.", "#notice");
  await anna.open("#" + course + "/" + work.id);
  await anna.see("Beobachten: 2,5 von 3", "#view");
  await anna.see("Genau beschrieben", "#view");
  await anna.see("6,5 von 7 Punkten", "#view");
  assert.deepEqual(errors, []);
});
