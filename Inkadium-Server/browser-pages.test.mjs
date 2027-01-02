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
