// The web app: paper of new pages, the hand after a page change, endless paper, the class view and a failing start.
import { browser, missing } from "./browser-helpers.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";

test("Webapp · Seiten", { skip: missing && "Firefox fehlt", timeout: 120000 }, async (t) => {
  const { person, password, errors, cmd } = await browser(t);
  const p = await person("admin", 1280, 860);
  await p.fill("login", { login: "admin", password });
  await p.open("app/");
  await p.until("document.body.classList.contains('ready')");
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const ask = async (code) => JSON.parse(await p.js(`(async()=>{const T=await import('/app/tools.js'),V=await import('/app/canvas.js'),S=await import('/app/store.js');return JSON.stringify(${code})})()`));
  const pointer = async (context, points) => cmd("input.performActions", { context, actions: [{ type: "pointer", id: "m", actions: [
    { type: "pointerMove", x: points[0][0], y: points[0][1] }, { type: "pointerDown", button: 0 }, ...points.slice(1).map(([x, y]) => ({ type: "pointerMove", x, y, duration: 30 })), { type: "pointerUp", button: 0 }] }] });

  // Who had the old preset gets A4 too.
  await p.js("localStorage.setItem('notizwerk-app',JSON.stringify({paper:'Endlos',hiddenTools:['Laser']}))");
  await p.open("app/?alt");
  await p.until("document.body.classList.contains('ready')");
  assert.deepEqual(await ask("[T.board.paper,T.board.sheets]"), ["A4 Hoch", 1]);
  await p.js("document.querySelector('dialog.workspace')?.close()");
  await p.js("document.querySelector('.rail .plus').click()");
  await p.until("document.querySelector('dialog input')");
  await p.js("(()=>{const i=document.querySelector('dialog input');i.value='Mathe';i.form.requestSubmit()})()");
  await p.until("document.querySelector('.bookhead')?.innerText.includes('Mathe')");
  assert.deepEqual(await ask("[T.current().paper,T.board.tool]"), ["A4 Hoch", "Hand"]);
  // The three switches of before 1.11 are kept.
  await p.until("!document.querySelector('.tools [title=Laser]')");

  // Three sheets for new pages, and the hand again on every other page.
  await ask("(T.set({sheets:3,tool:'Stift'}),0)");
  await p.js("document.querySelector('.outline footer [title=\"Neue Seite\"]').click()");
  await p.until("document.querySelectorAll('.tree .page').length===2");
  assert.deepEqual(await ask("[T.current().paper,T.current().sheets,T.board.tool]"), ["A4 Hoch", 3, "Hand"]);
  await ask("(T.set({tool:'Stift'}),0)");
  await p.js("document.querySelectorAll('.tree .page')[0].click()");
  await p.until("document.querySelector('.tree .page.on')===document.querySelectorAll('.tree .page')[0]");
  assert.equal((await ask("T.board.tool")), "Hand");

  // Endless and back, both can be undone, nothing is lost.
  await p.press("Ansicht");
  const before = await ask("T.current().items");
  await p.press("Endlos", ".tools");
  assert.deepEqual(await ask("[T.current().paper,T.current().items]"), ["Endlos", before]);
  await p.js("document.querySelector('[title=Zurück]').click()");
  assert.equal((await ask("T.current().paper")), "A4 Hoch");
  await p.press("Endlos", ".tools");
  assert.equal(await ask("T.board.paper"), "A4 Hoch", "Die Seite ändert nicht die Voreinstellung");
  await p.shot("endlos");

  // At the edge of the A4 sheet a second pull opens endless paper, to the left as well as to the right.
  await wait(200);
  const [cx, cy] = JSON.parse(await p.js("JSON.stringify((r=>[Math.round(r.left+r.width/2),Math.round(r.top+r.height/2)])(document.querySelector('.stage').getBoundingClientRect()))"));
  for (const way of [1, -1]) {
    await ask("(V.standard(),0)");
    await wait(1200);
    const start = await ask("V.view.x");
    await pointer(p.context, [[cx, cy], [cx + way * 100, cy], [cx + way * 200, cy]]);
    assert.equal(await ask("V.view.x"), start, "hält an der Kante");
    await pointer(p.context, [[cx, cy], [cx + way * 100, cy], [cx + way * 200, cy]]);
    assert.ok(way * ((await ask("V.view.x")) - start) > 100, "öffnet beim zweiten Zug");
  }
  await ask("(V.standard(),0)");

  // Tape that is uncovered shows in the class view, and another page covers everything again.
  await ask("(T.set({tool:'Hand'}),T.edit(s=>({...s,items:[...s.items,{id:crypto.randomUUID().toUpperCase(),kind:'Rechteck',role:'klebeband',box:[[100,200],[200,80]],fill:'FFCC00',ink:{color:'FFCC00',width:1,end:'000000',gradient:false,smooth:0,enabled:true},points:[],value:'',asset:'',index:1,locked:false,hidden:false}]})),0)");
  const { context: other } = await cmd("browsingContext.create", { type: "tab", referenceContext: p.context });
  const klasse = (expression) => cmd("script.evaluate", { expression, awaitPromise: true, target: { context: other } }).then((r) => r.result?.value);
  await cmd("browsingContext.navigate", { context: other, url: (await p.js("location.origin")) + "/app/#klasse", wait: "complete" });
  const open = async (count) => {
    for (let i = 0; i < 100; i++) {
      if ((await klasse("document.body.classList.contains('ready') ? import('/app/canvas.js').then(V=>V.uncovered().length) : -1")) === count) return;
      await wait(50);
    }
    assert.fail("Im Präsentationstab sind nicht " + count + " Streifen offen");
  };
  await open(0);
  await p.front();
  const tap = JSON.parse(await p.js("import('/app/canvas.js').then(({view:v})=>{const r=document.querySelector('.stage').getBoundingClientRect();return JSON.stringify([Math.round(r.left+v.x+200*v.z),Math.round(r.top+v.y+240*v.z)])})"));
  await pointer(p.context, [tap]);
  await open(1);
  await p.js("document.querySelectorAll('.tree .page')[1].click()");
  await open(0);
  await p.js("document.querySelectorAll('.tree .page')[0].click()");
  await open(0);
  await cmd("browsingContext.close", { context: other });

  // Side panels grow and shrink too: the column of pages to the right, the brush studio to the left.
  for (const [open, box, key, way] of [["0", ".side", ".side-edge", "ArrowRight"], ["import('/app/ui.js').then(U=>U.toggleStudio())", ".studio", ".studio-edge", "ArrowLeft"]]) {
    await p.js(open);
    await p.until(`!document.querySelector('${box}').hidden`);
    const width = () => p.js(`document.querySelector('${box}').offsetWidth`), was = await width();
    await p.js(`document.querySelector('${key}').dispatchEvent(new KeyboardEvent('keydown',{key:'${way}',bubbles:true}))`);
    assert.equal(await width(), was + 20);
    await p.js(`document.querySelector('${key}').dispatchEvent(new MouseEvent('dblclick',{bubbles:true}))`);
    assert.equal(await width(), was);
  }
  await p.shot("pinselstudio");
  await p.js("import('/app/ui.js').then(U=>U.toggleStudio())");

  // Finding 12: going away and back before the next picture leaves nothing uncovered.
  assert.equal(await p.js("(async()=>{const V=await import('/app/canvas.js'),U=await import('/app/ui.js'),S=await import('/app/store.js'),T=await import('/app/tools.js');const pages=S.tree(S.state.book).treePages(),a=S.state.page;V.uncover([T.current().items.find(t=>t.role==='klebeband').id]);U.go(pages.find(x=>x!==a));U.go(a);return V.uncovered().length})()"), 0);

  // Finding 10: however wide the columns were dragged or saved, the sheet keeps its place.
  await p.js("localStorage.setItem('notizwerk-sizes',JSON.stringify({Spalte:[1200,0],Pinselstudio:[1200,0]}))");
  await p.open("app/?breit");
  await p.until("document.body.classList.contains('ready') && document.querySelector('.stage').offsetWidth");
  await p.js("document.querySelector('dialog.workspace')?.close()");
  await p.js("import('/app/ui.js').then(U=>U.toggleStudio())");
  await p.until("!document.querySelector('.studio').hidden");
  for (const width of [1280, 900]) {
    await cmd("browsingContext.setViewport", { context: p.context, viewport: { width, height: 860 } });
    await wait(200);
    const [stage, edge] = JSON.parse(await p.js("JSON.stringify([document.querySelector('.stage').offsetWidth,document.querySelector('.studio-edge').getBoundingClientRect().right])"));
    assert.ok(stage >= 280 && edge <= width, `Fenster ${width}: Blatt ${stage}, Griff ${edge}`);
  }
  await cmd("browsingContext.setViewport", { context: p.context, viewport: { width: 1280, height: 860 } });
  await p.js("localStorage.removeItem('notizwerk-sizes')");
  await p.js("import('/app/ui.js').then(U=>U.toggleStudio())");
  await p.open("app/?weiter");
  await p.until("document.body.classList.contains('ready') && document.querySelector('.tree .page')");
  await p.js("document.querySelector('dialog.workspace')?.close()");

  // The size of the bars: one slider, from the window and from "Ansicht", at once and kept.
  const bars = () => p.js("JSON.stringify(['.top','.tools','.rail','.chip','.tools .icon svg','.stage'].map(q=>{const r=document.querySelector(q).getBoundingClientRect();return [Math.round(r.width),Math.round(r.height)]}))").then(JSON.parse);
  const slide = (value) => p.js(`(()=>{const i=document.querySelector('[aria-label="Größe der Leisten"]');i.value=${value};i.dispatchEvent(new Event('input'))})()`);
  await p.press("Zeichnen");
  const normal = await bars();
  const shots = async (size) => {
    await p.shot("leisten-" + size);
    await cmd("browsingContext.setViewport", { context: p.context, viewport: { width: 390, height: 760 } });
    await wait(250);
    assert.ok(await p.js("document.documentElement.scrollWidth<=innerWidth && [...document.querySelectorAll('.top button, .chip button')].filter(b=>b.offsetParent).every(b=>{const r=b.getBoundingClientRect();return r.left>=0&&r.right<=innerWidth+1})"), size + ": nichts ragt über den Rand");
    await p.shot("leisten-schmal-" + size);
    await cmd("browsingContext.setViewport", { context: p.context, viewport: { width: 1280, height: 860 } });
    await wait(250);
  };
  await shots(100);
  await p.press("Ansicht");
  await p.js("document.querySelector('.tools [title=\"Größe der Leisten\"]').click()");
  await p.until("document.querySelector('.pop [aria-label=\"Größe der Leisten\"]')");
  await p.shot("regler-ansicht");
  for (const size of [60, 140]) {
    await p.js("document.querySelector('.pop') || document.querySelector('.tools [title=\"Größe der Leisten\"]').click()");
    await slide(size);
    assert.equal(await p.js("document.querySelector('.pop output').textContent"), size + " %");
    await p.js("document.body.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}))");
    await p.press("Zeichnen");
    await wait(250);
    const now = await bars();
    for (const [k, name] of [[0, "oben"], [1, "Werkzeuge"], [4, "Symbol"]]) assert.ok(size < 100 ? now[k][1] < normal[k][1] : now[k][1] > normal[k][1], `${name} bei ${size}: ${now[k]} gegen ${normal[k]}`);
    assert.ok(size < 100 ? now[2][0] < normal[2][0] && now[5][1] > normal[5][1] : now[2][0] > normal[2][0] && now[5][1] < normal[5][1], "Heftleiste und Blatt");
    await shots(size);
    await p.press("Ansicht");
  }
  // The way back works in a narrow window at the largest size.
  await cmd("browsingContext.setViewport", { context: p.context, viewport: { width: 390, height: 760 } });
  await p.js("document.querySelector('.topright [title=\"Weitere Funktionen\"]').click()");
  await p.press("Leisten anpassen …", ".menu");
  await p.press("Zurücksetzen", ".bars");
  assert.equal(await p.js("document.querySelector('.bars .scale output').textContent + getComputedStyle(document.documentElement).getPropertyValue('--bars')"), "100 %1");
  await p.shot("regler-schmal");
  await slide(80);
  await p.js("document.querySelector('dialog.barsWindow').close()");
  await cmd("browsingContext.setViewport", { context: p.context, viewport: { width: 1280, height: 860 } });
  await p.open("app/?gemerkt");
  await p.until("document.body.classList.contains('ready')");
  assert.equal(await p.js("getComputedStyle(document.documentElement).getPropertyValue('--bars')"), "0.8");
  await p.js("document.querySelector('dialog.workspace')?.close()");

  // "Mehr" and "Ansicht" stay within reach at every width and size of the bars.
  await p.press("Ansicht");
  const lost = [];
  for (const width of [320, 360, 600, 860, 900, 1000, 1100, 1280]) {
    await cmd("browsingContext.setViewport", { context: p.context, viewport: { width, height: 760 } });
    for (const size of [60, 100, 140]) {
      await p.js(`document.documentElement.style.setProperty('--bars',${size / 100})`);
      await wait(80);
      const out = await p.js("['.topright [title=\\\"Weitere Funktionen\\\"]','.tabsrow [title=Ansicht]'].filter(q=>{const b=document.querySelector(q),r=b.getBoundingClientRect();return !(r.left>=0&&r.right<=innerWidth&&b.contains(document.elementFromPoint(r.x+r.width/2,r.y+r.height/2)))}).join()");
      if (out) lost.push(`${width}/${size}: ${out}`);
    }
  }
  assert.deepEqual(lost, []);
  // A redraw that changes nothing keeps the head and the row of books.
  assert.ok(await p.js("(async()=>{const T=await import('/app/tools.js');const all=()=>[...document.querySelectorAll('.path > *, .tabsrow > *, .topright > *, .rail > *')];const a=all();T.refresh();await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));const b=all();return a.length>8&&a.length===b.length&&a.every((n,i)=>n===b[i])})()"), "nichts neu gebaut");
  await p.js("document.documentElement.style.removeProperty('--bars')");
  await cmd("browsingContext.setViewport", { context: p.context, viewport: { width: 1280, height: 860 } });

  // A narrow window in the dark: nothing sticks out, and the window of the bars fits.
  await cmd("browsingContext.setViewport", { context: p.context, viewport: { width: 390, height: 760 } });
  await ask("(T.set({theme:'dark'}),document.documentElement.dataset.theme='dark',0)");
  await p.js("document.querySelector('.topright [title=\"Weitere Funktionen\"]').click()");
  await p.press("Leisten anpassen …", ".menu");
  await p.until("document.querySelector('dialog.barsWindow')");
  assert.ok(await p.js("(d=>d.getBoundingClientRect().right<=innerWidth && d.querySelector('.body').scrollWidth<=d.querySelector('.body').clientWidth)(document.querySelector('dialog.barsWindow'))"));
  await p.shot("leisten-schmal-dunkel");
  await p.js("document.querySelector('dialog.barsWindow').close()");
  await cmd("browsingContext.setViewport", { context: p.context, viewport: { width: 1280, height: 860 } });

  // The storage of the browser is locked: a message that stays, with the cause and a way to try again.
  const { script } = await cmd("script.addPreloadScript", { functionDeclaration: "() => Object.defineProperty(window, 'indexedDB', { configurable: true, get() { throw new DOMException('Zugriff verweigert', 'SecurityError'); } })", contexts: [p.context] });
  await p.open("app/?gesperrt");
  await p.until("document.querySelector('.wall')?.innerText.includes('Zugriff verweigert')");
  assert.match(await p.text(".wall"), /gesperrt oder voll[\s\S]*Erneut versuchen/);
  await p.shot("startfehler");
  await cmd("script.removePreloadScript", { script });
  await p.press("Erneut versuchen", ".wall");
  await p.until("document.body.classList.contains('ready')");
  assert.deepEqual(errors, []);
});
