// Rubric and anonymous show in a hidden Firefox.
import { browser, missing } from "./browser-helpers.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";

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
  const push = (id, kind, body) => teacher.call("push", { book, born, entries: [{ id, kind, base: 0, files: [], body: JSON.stringify(body) }] });
  await push(book, "node", { v: 1, node: { id: book.toUpperCase(), title: "Privat", kind: "Heft" } });
  await push(page, "page", { v: 3, page: { id: page.toUpperCase(), book: "", name: "Geheimer Titel", node: book.toUpperCase(), paper: "A4 Hoch", grid: "Blanko",
    items: [{ ...item, id: crypto.randomUUID().toUpperCase(), hidden: false }, { ...item, id: crypto.randomUUID().toUpperCase(), hidden: true }] } });
  await teacher.js("window.open('/app/', 'nb'); true");
  await teacher.press("Anonym zeigen …");
  await teacher.until("document.querySelector('dialog canvas')");
  await teacher.press("Kopfzeile abdecken", "dialog");
  assert.equal(await teacher.js("document.querySelector('dialog canvas').getContext('2d').getImageData(20,20,1,1).data[0]"), 34);
  await teacher.shot("anonym-vorschau");
  await teacher.press("Der Klasse zeigen", "dialog");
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
    assert.fail("Klassenfenster wartet auf " + expression);
  };
  await wait("!!document.querySelector('img[alt^=Anonym]')?.src.startsWith('data:image/jpeg')");
  assert.equal(await there("document.title"), "Präsentationsmodus");
  await wait("document.querySelector('img[alt^=Anonym]').naturalWidth === 1600");
  assert.ok(!(await there("document.body.innerText")).includes("Anna"));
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
  assert.ok(await there("got.every((m) => !('name' in m.page) && m.page.items.length === 1)"), "Nur Sichtbares, kein Titel");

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
