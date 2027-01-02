// Web timers in a hidden Firefox: sound after a reload, one tab only, names while typing.
import { browser, missing } from "./browser-helpers.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";

test("Web-Timer", { skip: missing && "Firefox fehlt" }, async (t) => {
  const { person, password, cmd, errors } = await browser(t);
  const p = await person("admin", 1200, 800);
  await p.fill("login", { login: "admin", password });
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const click = async (page, selector) => {
    const [x, y] = JSON.parse(await page.js(`(()=>{const r=document.querySelector(${JSON.stringify(selector)}).getBoundingClientRect();return JSON.stringify([r.x+r.width/2,r.y+r.height/2])})()`));
    await cmd("input.performActions", { context: page.context, actions: [{ type: "pointer", id: "m", actions: [
      { type: "pointerMove", x: Math.round(x), y: Math.round(y) }, { type: "pointerDown", button: 0 }, { type: "pause", duration: 40 }, { type: "pointerUp", button: 0 }] }] });
  };
  const type = (text) => cmd("input.performActions", { context: p.context, actions: [{ type: "key", id: "k", actions: [...text].flatMap((value) => [{ type: "keyDown", value }, { type: "keyUp", value }]) }] });
  const quick = { id: "0", name: "Timer", duration: 300, left: 300, end: 0, rang: false };
  const group = (id, ms) => ({ id, name: "Gruppe " + id, duration: 90, left: 90, end: ms ? Date.now() + ms : 0, rang: false });
  const store = (...groups) => p.js(`localStorage.setItem("inkadium-timer", ${JSON.stringify(JSON.stringify([quick, ...groups]))})`);
  // Counts tones: three make one signal.
  const count = (page) => page.js("(()=>{window.beeps=0;const make=AudioContext.prototype.createOscillator;AudioContext.prototype.createOscillator=function(){window.beeps++;return make.call(this)}})()");
  const ready = async (page) => (await page.until("document.querySelector('.timer .time')"), await count(page));

  await p.open("app/");
  await p.until("document.querySelector('.timer .time')");
  await store(group("1", 1500));
  await p.js("window.old=true; location.reload()");
  await p.until("!window.old && document.querySelector('.timer .time')");
  await count(p);
  await p.until("document.querySelector('.timer.over')");
  await wait(600);
  assert.equal(await p.js("window.beeps"), 0, "ohne Klick darf der Browser keinen Ton abspielen");
  await click(p, ".timer .time");
  await p.until("window.beeps === 3");
  await wait(600);
  assert.equal(await p.js("window.beeps"), 3, "genau ein nachgeholtes Signal");
  assert.ok(await p.js("!!document.querySelector('.timer.over')"));

  // Two open tabs: one of them rings.
  await p.js("localStorage.clear()");
  await p.open("app/");
  const { context } = await cmd("browsingContext.create", { type: "tab", referenceContext: p.context });
  const value = async (expression) => (await cmd("script.evaluate", { expression, awaitPromise: true, target: { context }, userActivation: true })).result.value;
  const other = { context, js: value, until: async (e) => { for (let i = 0; i < 150 && !(await value(`!!(${e})`)); i++) await wait(40); } };
  await cmd("browsingContext.navigate", { context, url: await p.js("location.href"), wait: "complete" });
  await ready(other);
  await cmd("browsingContext.activate", { context: p.context });
  await ready(p);
  await store(group("1", 2500));
  await p.js("window.old=true; location.reload()");
  await p.until("!window.old && document.querySelector('.timer .time')");
  await count(p);
  await cmd("browsingContext.navigate", { context, url: await p.js("location.href"), wait: "complete" });
  await ready(other);
  for (const page of [other, p]) {
    await cmd("browsingContext.activate", { context: page.context });
    // Any action will do, here a key.
    await cmd("input.performActions", { context: page.context, actions: [{ type: "key", id: "k", actions: [{ type: "keyDown", value: "\uE008" }, { type: "keyUp", value: "\uE008" }] }] });
  }
  await p.until("document.querySelector('.timer.over')");
  await other.until("document.querySelector('.timer.over')");
  await wait(2000);
  assert.equal((await p.js("window.beeps")) + (await other.js("window.beeps")), 3, "nur ein Tab klingelt");
  await cmd("browsingContext.close", { context });

  // Names: kept while typing, also when another timer runs out, and the next click counts.
  await store(group("1"), group("2", 2500));
  await p.open("app/");
  await p.until("document.querySelector('.timer .time')");
  await click(p, ".timer .time");
  await p.until("document.querySelector('dialog input[aria-label=\"Name des Timers\"]')");
  await p.js("(()=>{const i=document.querySelector('dialog input[aria-label=\"Name des Timers\"]');i.id='name';i.focus();i.select()})()");
  await type("Säure");
  assert.match(await p.js("localStorage.getItem('inkadium-timer')"), /Säure/, "schon beim Tippen übernommen");
  await p.until("document.querySelector('.timer.over')");
  assert.equal(await p.js("document.activeElement.id + ' ' + document.activeElement.value"), "name Säure", "Zeile bleibt beim Ablauf stehen");
  await type("n");
  await p.js("document.querySelector('dialog [aria-label=\"Säuren starten\"]').id='go'");
  await click(p, "#go");
  await p.until("JSON.parse(localStorage.getItem('inkadium-timer'))[1].end > 0");
  assert.equal(await p.js("JSON.parse(localStorage.getItem('inkadium-timer'))[1].name"), "Säuren");
  assert.equal(await p.js("document.querySelector('#go').textContent"), "Anhalten", "derselbe Knopf");
  assert.deepEqual(errors, []);
});
