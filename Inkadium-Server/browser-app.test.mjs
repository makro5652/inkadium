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
  const content = { v: 3, extra: 7, page: { id: page.toUpperCase(), book: "", name: "Zelle", node: book.toUpperCase(), paper: "A4 Hoch", sheets: 2, grid: "Punkte", kommt: "noch", items: [item, odd] } };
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
  await p.js("document.querySelector('.topright [title=Startseite]').click()");
  await p.see("Zuletzt geöffnet", "dialog");
  await p.press("Gestalten", ".shelf");
  await p.js("(()=>{const s=document.querySelector('.coverFields select');s.value='Bögen';s.dispatchEvent(new Event('change'))})()");
  await p.js("document.querySelector('.colorChoices button').click()");
  await p.shot("einband");
  await p.press("Einband speichern", ".coverFields");
  await p.until("document.querySelector('.shelf .cover')?.dataset.pattern==='Bögen'");
  await p.shot("startseite");
  await p.press("Daneben anzeigen", "dialog");
  await p.see("Lesekopie", ".reference");
  await p.js("document.body.dispatchEvent(new KeyboardEvent('keydown',{key:'k',ctrlKey:true,bubbles:true}))");
  await p.press("Vorlagen", "dialog");
  await p.see("Blanko", "dialog");
  await p.js("document.querySelector('dialog.workspace').close()");
  await p.js("document.querySelector('.topright [title=Startseite]').click()");
  await p.press("Anpassen", "dialog");
  await p.press("Leisten anpassen …", "dialog");
  await p.until("document.querySelector('dialog.barsWindow')");
  await p.js("(()=>{const s=document.querySelector('.bars [aria-label=\\\"Lage der Werkzeugzeile\\\"]');s.value='unten';s.dispatchEvent(new Event('change'))})()");
  await p.until("document.body.dataset.edge==='unten'");
  await p.js("document.querySelector('dialog.barsWindow').close()");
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
  await p.press("Präsentationsmodus", ".menu");
  await p.until("document.body.classList.contains('class')");
  await p.until("!document.querySelector('.reference')");
  await shortcut("b");
  await p.until("!document.querySelector('.blackout').hidden");
  await shortcut("b");
  await p.until("document.querySelector('.blackout').hidden");
  await p.shot("praesentation");
  await shortcut("Escape");
  await p.until("!document.body.classList.contains('class')");
  await p.until("!document.querySelector('.reference')");
  // Bars of one's own: hide, reach what is hidden, reorder, size, reset.
  const bars = async () => {
    await p.press("Mehr", ".topright");
    await p.press("Leisten anpassen …", ".menu");
    await p.until("document.querySelector('dialog.barsWindow')");
  };
  const tick = (name) => p.js(`document.querySelector('.bars li[data-name="${name}"] input').click()`);
  const row = (start) => p.until(`[...document.querySelectorAll('.tools>button')].map(b=>b.title).join().startsWith('${start}')`);
  await bars();
  assert.ok(await p.js("document.querySelector('.bars li[data-name=Hand] input').disabled"), "Unverzichtbares bleibt");
  await tick("Laser");
  await p.until("!document.querySelector('.tools [title=Laser]')");
  await tick("Formen");
  await p.until("!document.querySelector('.tools [title=Formen]')");
  await p.js("document.querySelector('.bars li[data-name=Lasso] button[data-way=\"0\"]').click()");
  await row("Lasso,Auswahl,Hand");
  assert.equal(await p.js("document.activeElement.closest('li')?.dataset.name"), "Lasso", "Tastatur bleibt beim Eintrag");
  // Dragging does the same.
  await p.js("(()=>{const r=n=>document.querySelector(`.bars li[data-name=${n}]`),d=new DataTransfer(),go=(e,t)=>e.dispatchEvent(new DragEvent(t,{bubbles:true,cancelable:true,dataTransfer:d}));go(r('Hand'),'dragstart');go(r('Lasso'),'drop')})()");
  await row("Hand,Lasso,Auswahl");
  await p.js("(()=>{const i=document.querySelector('.bars [aria-label=\\\"Größe der Leisten\\\"]');i.value='120';i.dispatchEvent(new Event('input'))})()");
  await p.until("document.querySelector('.topright button').offsetHeight>=52");
  // The window grows with its handle and remembers it, a double click sets it back.
  const width = () => p.js("document.querySelector('dialog.barsWindow').offsetWidth");
  const before = await width();
  await p.js("document.querySelector('dialog.barsWindow>.grip').dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowRight',bubbles:true}))");
  assert.equal(await width(), before + 20);
  await p.shot("leisten");
  await p.js("document.querySelector('dialog.barsWindow').close()");
  await bars();
  assert.equal(await width(), before + 20);
  await p.js("document.querySelector('dialog.barsWindow>.grip').dispatchEvent(new MouseEvent('dblclick',{bubbles:true}))");
  assert.equal(await width(), before);
  await p.js("document.querySelector('dialog.barsWindow').close()");
  // Hidden entries stay reachable, their menus too.
  await p.press("Mehr", ".topright");
  await p.press("Ausgeblendete Einträge", ".menu");
  await p.press("Formen · Werkzeugzeile Zeichnen", ".menu");
  await p.until("document.querySelector('.menu')?.innerText.includes('Koordinatensystem')");
  assert.ok(await p.js("document.querySelector('.menu').getBoundingClientRect().left>100"), "Menü öffnet bei Mehr");
  await p.js("document.querySelector('.menu button').dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}))");
  await bars();
  await p.press("Alles zurücksetzen", ".bars");
  await p.js("document.querySelector('dialog.barsWindow').close()");
  await p.until("document.querySelector('.tools [title=Laser]') && getComputedStyle(document.documentElement).getPropertyValue('--bars')==='1' && document.body.dataset.edge==='oben'");
  await row("Auswahl,Lasso,Hand");
  // For the rest of the test the tool row stays below.
  await bars();
  await p.js("(()=>{const s=document.querySelector('.bars [aria-label=\"Lage der Werkzeugzeile\"]');s.value='unten';s.dispatchEvent(new Event('change'))})()");
  await p.js("document.querySelector('dialog.barsWindow').close()");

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

  // The pen bar belongs to the pens. A sticky note is a filled card and a text in one group.
  assert.equal(await p.js("document.querySelector('.penbar').hidden"), false);
  assert.equal(await p.js("document.querySelectorAll('.penbar .pen .art').length"), 7);
  await p.shot("app-stiftleiste");
  await p.js("document.querySelector('.tools [title=Einfügen]').click()");
  await p.press("Haftnotiz", ".menu");
  await p.press("Gelb", ".menu");
  await p.until("document.querySelector('.penbar').hidden");
  await saved();
  [now] = await load({ id: book, born });
  const note = now.body.page.items.slice(3);
  assert.deepEqual(note.map((t) => t.kind), ["Rechteck", "Text"]);
  assert.equal(note[0].fill, "FFE98A");
  assert.ok(note[0].group && note[0].group === note[1].group);
  await p.shot("app-haftnotiz");
  await p.js("document.querySelector('[title=Zurück]').click()");
  await p.until("document.querySelector('.saved').textContent==='Sichere …'");
  await saved();
  [now] = await load({ id: book, born });
  assert.equal(now.body.page.items.length, 3);
  await p.js("document.querySelector('.pen[title=Kugelschreiber]').click()");

  // The same page changes elsewhere while the browser has a change of its own.
  const other = { ...item, id: crypto.randomUUID().toUpperCase(), box: [[95, 395], [310, 10]] };
  await push(page, "page", now.rev, { ...now.body, page: { ...now.body.page, items: [...now.body.page.items, other] } });
  await draw([300, 600], [460, 600]);
  await p.until("document.querySelector('.saved').textContent==='Sichere …'");
  await saved();
  [now] = await load({ id: book, born });
  assert.equal(now.body.page.items.length, 5);
  assert.deepEqual([now.body.v, now.body.page.sheets], [3, 2]);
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
  await p.until("document.body.dataset.edge==='unten'");
  await p.until("document.querySelector('.bookhead')?.innerText.includes('Physik')");
  const list = (await p.call("books")).books.find((b) => b.title === "Physik");
  const [physik] = await load(list);
  assert.ok(physik.body.page.items.some((x) => x.value === "Kraft\nWeg"));
  const [free, held, pulled, axes, ...rest] = physik.body.page.items.slice(-4);
  assert.deepEqual([free, held, pulled, axes].map((x) => x.kind), ["Stift", "Linie", "Linie", "Linie"]);
  assert.ok(Math.abs(pulled.box[1][0] / held.box[1][0] - 2) < 0.1, "doppelt so breit");
  assert.deepEqual([axes.points.length, rest.length], [9, 0]);
  assert.equal((await load(list, "order")).length, 1);
  await p.press("Mehr", ".topright");
  await p.press("Lernkarten", ".menu");
  const addCard = async (front) => {
    await p.js(`document.querySelector('.study [placeholder=Frage]').value='${front}';document.querySelector('.study [placeholder=Antwort]').value='Rückseite'`);
    await p.press("Karte hinzufügen", ".study");
  };
  await addCard("Eins");
  await addCard("Zwei");
  await p.js("document.querySelector('.study [type=checkbox]').click()");
  await p.press("Antwort", ".study");
  await p.press("Gewusst", ".study");
  assert.equal(await p.js("document.querySelector('.study .card').textContent"), "Zwei");
  await addCard("Drei");
  assert.equal(await p.js("document.querySelector('.study .card').textContent"), "Drei");
  await p.js("document.querySelector('dialog').close()");
  await saved();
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
  // Everything at once, pages with subpages included.
  const none = (arrow) => p.until(`!document.querySelector('.tree ${arrow}')`);
  await p.js("document.querySelector('.treehead [aria-label=\"Alle einklappen\"]').click()");
  await none(".arrow.open");
  await p.js("[...document.querySelectorAll('.treehead .drop')].find(b=>b.textContent.includes('Gliedern')).click()");
  await p.js("[...document.querySelectorAll('.menu button')].find(b=>b.textContent.trim()==='Alle ausklappen').click()");
  await none(".arrow:not(.open)");
  await shows([first, "22px", "44px"].join());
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
  const pdf = `%PDF-1.4
1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj
2 0 obj<</Type/Pages/Kids[3 0 R 4 0 R]/Count 2>>endobj
3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 800 500]/Resources<<>>>>endobj
4 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 500 800]/Resources<<>>>>endobj
trailer<</Root 1 0 R>>
%%EOF`;
  await p.js(`window.imported = import('/app/insert.js').then(m => m.insertPDF(new File([${JSON.stringify(pdf)}], 'Plan.pdf'))); true`);
  await p.press("Als eine Seite · 2 Blätter", "dialog");
  await p.js("window.imported");
  await saved();
  let plan;
  for (let i = 0; i < 100 && !plan; i++) {
    plan = (await load(list)).find((e) => e.body.page.name === "Plan")?.body;
    if (!plan) await new Promise((ok) => setTimeout(ok, 50));
  }
  assert.deepEqual([plan.v, plan.page.paper, plan.page.sheets], [3, "A4 Quer", 2]);
  assert.deepEqual(plan.page.items.map((t) => [t.index, t.locked]), [[1, true], [2, true]]);
  assert.ok(plan.page.items[1].box[0][1] >= 595);
  assert.ok(await p.js(`(async () => {
    const P = await import('/app/panels.js'), V = await import('/app/canvas.js'), S = await import('/app/store.js');
    const page = S.page(S.state.page), long = { ...page, sheets: 100 }, rects = P.rects(long);
    const { drawPage } = await import('/app/render.js');
    const edge = (plain) => {
      const c = document.createElement('canvas').getContext('2d');
      c.translate(0, 10.5 - rects[1][1]);
      drawPage(c, { ...long, items: [], tint: 'FF0000' }, null, { plain });
      return c.getImageData(5, 10, 1, 2).data.join();
    };
    V.panBy(0, -500, true);
    const left = V.view.y;
    V.show(S.state.page);
    const kept = left !== 25 && V.view.y === left;
    V.show('neu');
    return kept && edge(false) !== edge(true) && edge(true) === '255,0,0,255,255,0,0,255'
      && V.view.y === 25 && rects.length === 100 && rects[99][1] === 99 * rects[0][3]
      && P.thumb(long, 100, 4).height === P.thumb({ ...long, sheets: 1 }, 100, 4).height;
  })()`));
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

test("Webapp · Ebenen", { skip: missing && "Firefox fehlt", timeout: 120000 }, async (t) => {
  const { person, password, errors, cmd } = await browser(t);
  const p = await person("admin", 1280, 860);
  await p.fill("login", { login: "admin", password });
  const ink = { color: "FF0000", end: "00A991", gradient: false, width: 10, smooth: 0, enabled: true };
  const uid = () => crypto.randomUUID().toUpperCase();
  const rect = (layer, [x, y, w, h], fill, more) => ({ id: uid(), kind: "Rechteck", box: [[x, y], [w, h]], ink: { ...ink, color: fill, width: 1 }, fill, points: [], value: "", asset: "", index: 1, locked: false, hidden: false, ...(layer ? { layer } : {}), ...more });

  // What the canvas shows, straight and from the tiles of the second time.
  await p.open("app/");
  const look = async (page, ...points) => {
    const [a, b] = JSON.parse(await p.js(`import('/app/render.js').then(({drawPage})=>{const c=document.createElement('canvas').getContext('2d');const get=()=>{c.clearRect(0,0,300,150);drawPage(c,${JSON.stringify(page)},null,{});return ${JSON.stringify(points)}.map(([x,y])=>[...c.getImageData(x,y,1,1).data].slice(0,3))};return JSON.stringify([get(),get()])})`));
    assert.deepEqual(a, b, "Kacheln wie direkt gezeichnet");
    return a;
  };
  const near = (a, b) => a.forEach((c, i) => c.forEach((v, k) => assert.ok(Math.abs(v - b[i][k]) <= 1, JSON.stringify([a, b]))));
  const sheet = (items, layers, more) => ({ id: uid(), paper: "A4 Hoch", grid: "Blanko", items, ...(layers ? { layers } : {}), ...more });
  const low = rect("A", [0, 0, 100, 100], "FF0000"), high = rect("B", [50, 0, 100, 100], "0000FF"), twice = rect("B", [60, 20, 100, 60], "0000FF");
  const spots = [[25, 50], [75, 50], [125, 50], [200, 50]], [R, B, W] = [[255, 0, 0], [0, 0, 255], [255, 255, 255]];
  const A = { name: "A" }, both = [low, high, twice];
  near(await look(sheet(both), ...spots), [R, B, B, W]);
  near(await look(sheet(both, [A, { name: "B" }]), ...spots), [R, B, B, W]);
  // Two objects of a layer do not add up.
  near(await look(sheet(both, [A, { name: "B", opacity: 0.5 }]), ...spots), [R, [127, 0, 128], [127, 127, 255], W]);
  near(await look(sheet(both, [A, { name: "B", blend: "Multiplizieren" }]), ...spots), [R, [0, 0, 0], B, W]);
  near(await look(sheet(both, [A, { name: "B", blend: "Negativ multiplizieren" }]), ...spots), [R, [255, 0, 255], W, W]);
  near(await look(sheet(both, [A, { name: "B", blend: "Zukunft" }]), ...spots), [R, B, B, W]);
  near(await look(sheet(both, [A, { name: "B", clip: true }]), ...spots), [R, B, W, W]);
  near(await look(sheet(both, [A, { name: "B", clip: true }], { off: ["A"] }), ...spots), [W, W, W, W]);
  near(await look(sheet(both, [{ ...A, clip: true }, { name: "B" }]), ...spots), [R, B, B, W]);
  // What is limited belongs to the picture of the layer below, as in the app.
  near(await look(sheet(both, [{ ...A, opacity: 0.5 }, { name: "B", clip: true }]), ...spots), [[255, 127, 127], [127, 127, 255], W, W]);
  const green = rect("C", [0, 0, 300, 100], "00FF00"), three = [green, low, high];
  near(await look(sheet(three, [{ name: "C" }, { ...A, blend: "Multiplizieren" }, { name: "B", clip: true }]), ...spots), [[0, 0, 0], [0, 0, 0], [0, 255, 0], [0, 255, 0]]);
  // A faded layer of highlighters still leaves black black.
  const black = rect("A", [0, 0, 100, 100], "000000"), mark = { ...rect("B", [0, 30, 300, 40]), kind: "Textmarker", points: [[0, 20], [300, 20]], ink: { ...ink, color: "FFFF00", width: 30 } };
  delete mark.fill;
  near(await look(sheet([black, mark], [A, { name: "B", opacity: 0.5 }]), [25, 50], [200, 50]), [[0, 0, 0], [255, 255, 197]]);

  // The first style writes the list down, and a locked worksheet gets a layer of its own, as in the app.
  const work = { ...rect(null, [0, 0, 500, 700], "FFFFFF"), kind: "PDF", locked: true }, note = rect(null, [0, 0, 9, 9], "FF0000"), mine = rect("Skizze", [0, 0, 9, 9], "FF0000");
  const began = JSON.parse(await p.js(`import('/app/tools.js').then(T=>JSON.stringify(T.started(${JSON.stringify(sheet([work, note, mine], null, { off: ["Notizen"] }))})))`));
  assert.deepEqual([began.layers.map((l) => l.name).slice(0, 5), began.items, began.off], [["Hintergrund", "Material", "Notizen", "Skizze", "Lösungen"], [{ ...work, layer: "Hintergrund" }, note, mine], ["Notizen", "Hintergrund"]]);

  // A page of the app with everything that is new, and fields nobody here knows.
  const book = crypto.randomUUID(), page = crypto.randomUUID();
  const { born } = await p.call("bookOn", { book, title: "Kunst" });
  const push = (id, kind, base, x) => p.call("push", { book, born, entries: [{ id, kind, base, files: [], body: JSON.stringify(x) }] });
  const stroke = (layer, y, more) => ({ id: uid(), kind: "Stift", box: [[95, y - 5], [310, 10]], ink, points: [[5, 5], [305, 5]], value: "", asset: "", index: 1, locked: false, hidden: false, layer, ...more });
  const below = stroke("Skizze", 200, { ink: { ...ink, tip: "Kreide", nib: "studio.neu", scatter: 0.3, hueJitter: 0.2 } }), middle = stroke("Mitte", 200), above = stroke("Oben", 200, { fremd: [1] });
  const content = { v: 4, extra: 7, page: { id: page.toUpperCase(), book: "", name: "Bild", node: book.toUpperCase(), paper: "A4 Hoch", grid: "Punkte", items: [below, middle, above], layers: [{ name: "Skizze", opacity: 0.4, neu: "x" }, { name: "Mitte" }, { name: "Oben", blend: "Zukunft", locked: true }] } };
  await push(book, "node", 0, { v: 1, node: { id: book.toUpperCase(), title: "Kunst", kind: "Heft" } });
  await push(page, "page", 0, content);
  const load = async () => JSON.parse((await p.call("pull", { books: [{ id: book, born, since: 0 }] })).books[0].entries.find((e) => e.id === page).body);
  const saved = () => p.until("document.querySelector('.saved')?.textContent==='Gesichert'");
  const change = async () => {
    await p.until("document.querySelector('.saved').textContent==='Sichere …'");
    await saved();
    return load();
  };
  await p.js(`location.href='/app/#heft/${book}';location.reload()`);
  await p.until("document.querySelector('.tree .page.on')");
  await saved();
  assert.ok(await p.js("document.querySelector('.locked').hidden"), "lässt sich beschreiben");
  // At a height of the sheet, along the strokes from x to x.
  const draw = async (y, from = 150, to = 350) => {
    const [x, top] = JSON.parse(await p.js("import('/app/canvas.js').then(({view:v})=>{const r=document.querySelector('.stage').getBoundingClientRect();return JSON.stringify([[r.left+v.x+" + from + "*v.z,r.left+v.x+" + to + "*v.z],r.top+v.y+" + y + "*v.z])})"));
    await cmd("input.performActions", { context: p.context, actions: [{ type: "pointer", id: "m", actions: [{ type: "pointerMove", x: Math.round(x[0]), y: Math.round(top) }, { type: "pointerDown", button: 0 }, { type: "pointerMove", x: Math.round(x[1]), y: Math.round(top), duration: 80 }, { type: "pointerUp", button: 0 }] }] });
  };
  const layer = async (name, ...path) => {
    await p.press("Ansicht");
    await p.press("Ebenen");
    for (const text of [name, ...path]) await p.js(`(()=>{const b=[...document.querySelectorAll('.menu button')].find(b=>b.textContent.trim().startsWith(${JSON.stringify(text)}));if(!b)throw Error('${text} fehlt: '+document.querySelector('.menu')?.innerText);b.click()})()`);
    await p.press("Zeichnen");
  };
  const names = (b) => b.page.items.map((x) => x.layer);
  await layer("Mitte", "Auf dieser Ebene");
  await p.js("document.querySelector('.pen[title=Kugelschreiber]').click()");
  await draw(300);
  let now = await change();
  assert.deepEqual([now.v, now.extra, now.page.layers, names(now)], [4, 7, content.page.layers, ["Skizze", "Mitte", "Mitte", "Oben"]]);
  assert.deepEqual([now.page.items[0], now.page.items[1], now.page.items[3]], [below, middle, above], "Unbekanntes bleibt erhalten");
  await p.shot("app-ebenen");
  // Three strokes on top of each other: the locked one stays, with the option also the one below.
  const eraser = "document.querySelector('[aria-label^=Radierer]')";
  await p.js(eraser + ".click()");
  await p.js(eraser + ".click()");
  await p.press("Nur aktive Ebene", ".menu");
  await draw(200, 250, 252);
  now = await change();
  assert.deepEqual(names(now), ["Skizze", "Mitte", "Mitte", "Mitte", "Oben"]);
  assert.deepEqual([now.page.items[0], now.page.items.at(-1)], [below, above]);
  await p.js(eraser + ".click()");
  await p.press("Nur aktive Ebene", ".menu");
  await draw(200, 210, 212);
  now = await change();
  assert.deepEqual([names(now).filter((n) => n === "Skizze").length, now.page.items.at(-1)], [2, above]);
  assert.deepEqual({ ...now.page.items[0].ink, enabled: true }, below.ink);
  // Nothing new on a locked layer, and nothing of it is selected.
  await layer("Oben", "Auf dieser Ebene");
  await p.js("document.querySelector('.pen[title=Kugelschreiber]').click()");
  await draw(400);
  await p.js("import('/app/tools.js').then(T=>T.add([]))");
  await p.until("document.body.innerText.includes('„Oben“ ist gesperrt')");
  assert.ok(await p.js(`import('/app/tools.js').then(T=>!T.free(T.current(),T.current().items.at(-1)))`));
  // The menu: look, order, lock and name.
  await layer("Mitte", "Deckkraft", "50 %");
  now = await change();
  assert.deepEqual([now.page.layers[1], now.page.items.length], [{ name: "Mitte", opacity: 0.5 }, 7], "kein neuer Strich auf der gesperrten Ebene");
  await layer("Mitte", "Mischmodus", "Multiplizieren");
  await change();
  await layer("Mitte", "Nach oben");
  now = await change();
  assert.deepEqual([now.page.layers.map((l) => l.name).slice(0, 3), names(now).at(-1)], [["Skizze", "Oben", "Mitte"], "Mitte"]);
  assert.deepEqual([now.page.layers[0], now.page.layers[1]], [content.page.layers[0], content.page.layers[2]]);
  await layer("Skizze", "Umbenennen");
  await p.until("document.querySelector('dialog input')");
  await p.js("(()=>{const i=document.querySelector('dialog input');i.value='Entwurf';i.form.requestSubmit()})()");
  now = await change();
  assert.deepEqual([now.page.layers[0], names(now)[0]], [{ ...content.page.layers[0], name: "Entwurf" }, "Entwurf"]);
  await p.shot("app-ebenen-menue");
  await p.js("document.querySelector('[title=Zurück]').click()");
  now = await change();
  assert.deepEqual([now.page.layers[0], names(now)[0]], [content.page.layers[0], "Skizze"]);
  assert.deepEqual(errors, []);
});
