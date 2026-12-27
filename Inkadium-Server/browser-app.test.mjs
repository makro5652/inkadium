// The web app: a new notebook, writing, reloading, and a page of the app with fields unknown here.
import { browser, missing } from "./browser-helpers.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";

test("Webapp", { skip: missing && "Firefox fehlt", timeout: 120000 }, async (t) => {
  const { person, password, errors, cmd } = await browser(t);
  const p = await person("admin", 1280, 860);
  await p.fill("login", { login: "admin", password });

  // A page as the app writes it, with an object and fields nobody here knows.
  const book = crypto.randomUUID(), page = crypto.randomUUID(), order = crypto.randomUUID();
  const ink = { color: "FF0000", end: "00A991", gradient: false, width: 10, smooth: 25, enabled: true, neu: 1 };
  const item = { id: crypto.randomUUID().toUpperCase(), kind: "Stift", box: [[95, 195], [310, 10]], ink, points: [[5, 5], [305, 5]], value: "", asset: "", index: 1, locked: false, hidden: false, neuesFeld: { a: [1.25] } };
  const odd = { ...item, id: crypto.randomUUID().toUpperCase(), kind: "Zukunft", box: [[100, 300], [80, 40]], points: [] };
  const content = { v: 1, extra: 7, page: { id: page.toUpperCase(), book: "", name: "Zelle", node: book.toUpperCase(), paper: "Endlos", grid: "Punkte", kommt: "noch", items: [item, odd] } };
  const { born } = await p.call("bookOn", { book, title: "Biologie" });
  const push = (id, kind, base, x) => p.call("push", { book, born, entries: [{ id, kind, base, files: [], body: JSON.stringify(x) }] });
  await push(book, "node", 0, { v: 1, node: { id: book.toUpperCase(), title: "Biologie", kind: "Heft" } });
  const { rev } = (await push(page, "page", 0, content)).results[0];
  const load = async (b, kind = "page") => (await p.call("pull", { books: [{ ...b, since: 0 }] })).books[0].entries.filter((e) => e.kind === kind && e.body).map((e) => ({ ...e, body: JSON.parse(e.body) }));

  const saved = () => p.until("document.querySelector('.saved')?.textContent==='Gesichert'");
  const draw = async (...points) => {
    const [x, y] = JSON.parse(await p.js("JSON.stringify((r=>[r.left,r.top])(document.querySelector('.stage').getBoundingClientRect()))"));
    const at = ([a, b]) => ({ x: Math.round(x + a), y: Math.round(y + b) });
    await cmd("input.performActions", { context: p.context, actions: [{ type: "pointer", id: "m", actions: [
      { type: "pointerMove", ...at(points[0]) }, { type: "pointerDown", button: 0 }, ...points.slice(1).map((q) => (typeof q === "number" ? { type: "pause", duration: q } : { type: "pointerMove", ...at(q), duration: 60 })), { type: "pointerUp", button: 0 }] }] });
  };
  // The overview lists every synced notebook, without a picture view, and opens the chosen one here.
  const second = crypto.randomUUID();
  const { born: born2 } = await p.call("bookOn", { book: second, title: "Zoologie" });
  await p.call("push", { book: second, born: born2, entries: [{ id: second, kind: "node", base: 0, files: [], body: JSON.stringify({ v: 1, node: { id: second.toUpperCase(), title: "Zoologie", kind: "Heft" } }) }] });
  await p.open("");
  await p.until("document.querySelectorAll('a.own').length===2");
  await p.js("[...document.querySelectorAll('a.own')].find(a=>a.innerText.includes('Zoologie')).click()");
  await p.until("document.querySelector('.bookhead')?.innerText.includes('Zoologie')");
  await p.open("");
  await p.until("document.querySelectorAll('a.own').length===2");
  await p.js("[...document.querySelectorAll('a.own')].find(a=>a.innerText.includes('Biologie')).click()");
  await p.until("document.querySelector('.tree .page.on')");
  await saved();
  const shortcut = (key) => p.js(`document.body.dispatchEvent(new KeyboardEvent("keydown",{key:"${key}", bubbles:true}))`);
  await shortcut("F1");
  await p.see("Radierer", "#inkGuide");
  await p.js("document.querySelector('#inkGuide input').value='Rückmeldungen';document.querySelector('#inkGuide input').oninput()");
  await p.see("Abgaben und Rückmeldungen", "#inkGuide");
  await p.shot("hilfe");
  await p.press("Schließen", "#inkGuide");
  await p.press("Mehr", ".topright");
  await p.press("Versionen …", ".menu");
  await p.press("Version sichern", ".menu");
  await p.js("document.querySelector('dialog input').value='Vor dem Unterricht'");
  await p.press("Sichern", "dialog");
  await p.press("Mehr", ".topright");
  await p.press("Versionen …", ".menu");
  await p.see("Diese Seite · 1", ".menu");
  await p.see("Vor dem Unterricht", ".menu");
  await p.js("document.querySelector('.menu button').dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}))");
  await p.press("Mehr", ".topright");
  await p.press("Klassenansicht", ".menu");
  await p.until("document.body.classList.contains('class')");
  await shortcut("b");
  await p.until("!document.querySelector('.blackout').hidden");
  await shortcut("b");
  await p.until("document.querySelector('.blackout').hidden");
  await p.shot("praesentation");
  await shortcut("Escape");
  await p.until("!document.body.classList.contains('class')");
  await p.press("Mehr", ".topright");
  await p.press("Werkzeugleiste anpassen", ".menu");
  await p.press("Laser", ".menu");
  await p.until("!document.querySelector('.tools [title=Laser]')");
  await p.press("Mehr", ".topright");
  await p.press("Werkzeugleiste anpassen", ".menu");
  await p.press("Zurücksetzen", ".menu");
  await p.until("document.querySelector('.tools [title=Laser]')");

  await p.js("document.querySelector('.pen[title=Kugelschreiber]').click()");
  await draw([300, 500], [380, 540], [460, 500]);
  await p.until("document.querySelector('.saved').textContent==='Sichere …'");
  await saved();
  let [now] = await load({ id: book, born });
  assert.deepEqual(now.body.page.items.slice(0, 2), [item, odd], "Unbekanntes bleibt erhalten");
  assert.deepEqual([now.body.extra, now.body.page.kommt], [7, "noch"]);
  const mine = now.body.page.items[2];
  assert.equal(mine.kind, "Stift");
  for (const k of ["id", "box", "ink", "points", "value", "asset", "index", "locked", "hidden"]) assert.ok(k in mine, k);
  for (const k of ["color", "end", "gradient", "width", "smooth", "enabled"]) assert.ok(k in mine.ink, k);

  // The same page changes elsewhere while the browser has a change of its own.
  const other = { ...item, id: crypto.randomUUID().toUpperCase(), box: [[95, 395], [310, 10]] };
  await push(page, "page", now.rev, { ...now.body, page: { ...now.body.page, items: [...now.body.page.items, other] } });
  await draw([300, 600], [460, 600]);
  await p.until("document.querySelector('.saved').textContent==='Sichere …'");
  await saved();
  [now] = await load({ id: book, born });
  assert.equal(now.body.page.items.length, 5);
  assert.ok(now.body.page.items.some((x) => x.id === other.id) && now.rev > rev);

  // A new notebook with writing on it.
  await p.js("document.querySelector('.rail .plus').click()");
  await p.until("document.querySelector('dialog input')");
  await p.js("(()=>{const i=document.querySelector('dialog input');i.value='Physik';i.form.requestSubmit()})()");
  await p.until("document.querySelector('.bookhead')?.innerText.includes('Physik')");
  await p.js("document.querySelector('.aa').click()");
  await draw([320, 300], [320, 300]);
  await p.until("document.activeElement.classList.contains('write')");
  await cmd("input.performActions", { context: p.context, actions: [{ type: "key", id: "k", actions: [..."Kraft\uE006Weg"].flatMap((value) => [{ type: "keyDown", value }, { type: "keyUp", value }]) }] });
  await p.js("[...document.querySelectorAll('.float button')].find(b=>b.textContent==='Fertig').click()");
  await saved();
  // Holding the pen still turns the stroke into a shape, pulling on makes it bigger.
  await p.js("document.querySelector('.pen[title=Kugelschreiber]').click()");
  const square = [[500, 300], [550, 301], [600, 300], [601, 350], [600, 400], [550, 401], [500, 400], [501, 350], [500, 303]];
  await draw(...square);
  await draw(...square, 800);
  await draw(...square, 800, [450, 253]);
  await p.js("document.querySelector('[aria-label=Formen]').click()");
  await p.until("document.querySelector('.menu')");
  await p.shot("app-formen");
  await p.js("[...document.querySelectorAll('.menu button')].find(b=>b.textContent.trim()==='Koordinatensystem').click()");
  await p.until("document.querySelector('.saved').textContent==='Sichere …'");
  await saved();
  await p.shot("app-hell");
  // The eraser for parts in its largest size cuts a wide gap, its menu shows the sizes.
  const eraser = "document.querySelector('[aria-label^=Radierer]')";
  await p.js(eraser + ".click()");
  await p.js(eraser + ".click()");
  await p.until("document.querySelector('.menu')");
  await p.shot("app-radierer");
  await p.js("[...document.querySelectorAll('.menu button')].find(b=>b.textContent.trim()==='Groß').click()");
  await draw([450, 300], [451, 300]);
  await p.until("document.querySelector('.saved').textContent==='Sichere …'");
  await saved();
  const cut = await p.js("JSON.parse(localStorage.getItem('notizwerk-app')).eraserSize");
  assert.equal(cut, "Groß");
  await p.js("document.querySelector('[aria-label^=Zurück]').click()");
  await p.until("document.querySelector('.saved').textContent==='Sichere …'");
  await saved();
  await p.js("location.reload()");
  await p.until("document.querySelector('.bookhead')?.innerText.includes('Physik')");
  const list = (await p.call("books")).books.find((b) => b.title === "Physik");
  const [physik] = await load(list);
  assert.ok(physik.body.page.items.some((x) => x.value === "Kraft\nWeg"));
  const [free, held, pulled, axes, ...rest] = physik.body.page.items.slice(-4);
  assert.deepEqual([free, held, pulled, axes].map((x) => x.kind), ["Stift", "Linie", "Linie", "Linie"]);
  assert.ok(Math.abs(pulled.box[1][0] / held.box[1][0] - 2) < 0.1, "doppelt so breit");
  assert.deepEqual([axes.points.length, rest.length], [9, 0]);
  assert.equal((await load(list, "order")).length, 1);
  // Subpages through the menu of a row: create, nest, fold, move up, delete the page above.
  const indents = () => p.js("[...document.querySelectorAll('.tree .page')].map(r=>r.style.marginLeft).join()");
  const choose = (n, text) => p.js(`(()=>{const r=document.querySelectorAll('.tree .page')[${n}];r.dispatchEvent(new MouseEvent('contextmenu',{bubbles:true,cancelable:true,clientX:80,clientY:200}));const b=[...document.querySelectorAll('.menu button')].find(b=>b.textContent.trim().startsWith(${JSON.stringify(text)}));if(!b)throw Error('Menü ohne '+${JSON.stringify(text)});b.click()})()`);
  const shows = (x) => p.until(`[...document.querySelectorAll('.tree .page')].map(r=>r.style.marginLeft).join()===${JSON.stringify(x)}`);
  await p.until("document.querySelector('.tree .page')");
  const first = await indents();
  await choose(0, "Neue Unterseite");
  await shows([first, "22px"].join());
  await choose(0, "Neue Seite darunter");
  await shows([first, "22px", "0px"].join());
  await choose(2, "Zur Unterseite von");
  await shows([first, "22px", "22px"].join());
  await choose(2, "Zur Unterseite von");
  await shows([first, "22px", "44px"].join());
  await saved();
  const pages = await load(list);
  const above = (x) => pages.find((e) => e.body.page.id === x.body.page.parent);
  const deep = pages.find((x) => above(x) && above(above(x)));
  assert.ok(deep && deep.body.v === 2 && above(above(deep)).body.v === 1);
  await p.js("document.querySelector('.tree .page .arrow').click()");
  await shows(first);
  await p.js("document.querySelector('.tree .page .arrow').click()");
  await shows([first, "22px", "44px"].join());
  await choose(2, "Eine Ebene höher");
  await shows([first, "22px", "22px"].join());
  // Dragging: on the middle of a row below that page, on its upper edge in front of it.
  const drag = (from, to, y) => p.js(`(()=>{const r=document.querySelectorAll('.tree .page'),a=r[${from}],b=r[${to}],k=b.getBoundingClientRect(),d=new DataTransfer(),go=(e,t)=>e.dispatchEvent(new DragEvent(t,{bubbles:true,cancelable:true,dataTransfer:d,clientX:k.left+20,clientY:k.top+${y}}));go(a,'dragstart');go(b,'dragover');go(b,'drop');go(a,'dragend')})()`);
  await drag(2, 1, 20);
  await shows([first, "22px", "44px"].join());
  await drag(1, 0, 3);
  await shows([first, "22px", "0px"].join());
  await drag(0, 2, 20);
  await shows([first, "22px", "44px"].join());
  await choose(2, "Eine Ebene höher");
  await shows([first, "22px", "22px"].join());
  await p.shot("app-unterseiten");
  await choose(0, "Löschen");
  await shows("0px,0px");
  await saved();
  // What lies in the archive would stay in the browser on purpose.
  await p.js("(async()=>{const {name}=(await indexedDB.databases())[0];const d=await new Promise(r=>{const q=indexedDB.open(name);q.onsuccess=()=>r(q.result)});await new Promise(r=>{const t=d.transaction('trash','readwrite');t.objectStore('trash').clear();t.oncomplete=r});d.close()})()");
  // Signing out on the overview leaves no notebooks in the browser.
  assert.equal(await p.js("indexedDB.databases().then(l=>l.length)"), 1);
  await p.open("");
  await p.until("document.querySelector('[data-do=logout]') && document.querySelector('main a[href^=\"/app\"]')");
  await p.js("document.querySelector('[data-do=logout]').click()");
  await p.until("document.querySelector('[name=login]')");
  assert.equal(await p.js("indexedDB.databases().then(l=>l.length)"), 0);
  assert.deepEqual(errors, []);
});
