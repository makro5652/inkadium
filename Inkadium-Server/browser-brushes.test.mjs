// The brushes of the studio. PINSELBILD=<file>.png also saves an overview of all of them.
import { browser, missing } from "./browser-helpers.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";
import { writeFileSync } from "node:fs";

test("Webapp · Pinsel", { skip: missing && "Firefox fehlt", timeout: 120000 }, async (t) => {
  const { person, password, errors } = await browser(t);
  const p = await person("admin", 1280, 860);
  await p.fill("login", { login: "admin", password });
  await p.open("app/");

  const result = JSON.parse(await p.js(`(${async function (overview) {
    const { drawItem, finish } = await import("/app/render.js");
    const { groups, styleOf, titleOf } = await import("/app/studio.js");
    const { stamps, turns, variants, variantOf } = await import("/app/brushes.js");
    const { fragments } = await import("/app/geo.js");
    const faults = [], check = (ok, text) => ok || faults.push(text), line = (x) => 60 + 22 * Math.sin(x / 38);
    const stroke = (ink, more) => finish({ id: crypto.randomUUID(), kind: "Stift", ink, points: Array.from({ length: 91 }, (_, i) => [i * 4 + 20, line(i * 4 + 20)]), tiltWidths: Array.from({ length: 91 }, (_, i) => 0.75 + 0.4 * Math.sin(i / 9)), ...more });
    const pixels = (...items) => {
      const c = new OffscreenCanvas(800, 240).getContext("2d");
      c.fillStyle = "#fff";
      c.fillRect(0, 0, 800, 240);
      c.scale(2, 2);
      for (const t of items) drawItem(c, t, null);
      return c.getImageData(0, 0, 800, 240).data;
    };
    const same = (a, b) => a.every((v, i) => v === b[i]);
    // Blocks of 8 pixels with another tone. Single grains do not count as a difference.
    const tones = (a) => {
      const sums = new Int32Array(9000);
      for (let i = 0; i < a.length; i++) if (i % 4 < 3) sums[(Math.floor(i / 25600) * 100 + Math.floor((i % 3200) / 32)) * 3 + (i % 4)] += a[i];
      return sums;
    };
    const differing = (a, b) => {
      let n = 0;
      for (let i = 0; i < a.length; i += 3) n += [0, 1, 2].some((k) => Math.abs(a[i + k] - b[i + k]) > 768);
      return n;
    };
    // Erases twice and compares everything that lies away from the cuts.
    const erased = (t, name) => {
      const cut = (t, x) => fragments(t, [x, line(x)], 6), first = cut(t, 150), second = cut(first[1], 270);
      check(first.length === 2 && second.length === 2, name + ": Teile " + first.length + ", " + second.length);
      const a = pixels(t), b = pixels(first[0], ...second);
      let n = 0;
      for (let i = 0; i < a.length; i += 4) {
        const x = (i % 3200) / 8;
        if (Math.abs(x - 150) >= 42 && Math.abs(x - 270) >= 42 && [0, 1, 2].some((k) => Math.abs(a[i + k] - b[i + k]) > 64)) n++;
      }
      check(n <= 12, name + ": nach dem Radieren " + n + " Bildpunkte anders");
    };
    const all = Object.entries(groups).flatMap(([group, names]) => names.map((name) => ({ name, group, title: titleOf(name), ink: styleOf(name) })));
    const seen = [], times = [];
    for (const { name, title, ink } of all) {
      const neutral = { ...ink, color: "205080", opacity: 1, width: 16 }, t = stroke(neutral), a = pixels(t), tone = tones(a);
      check(same(a, pixels(stroke(neutral))), title + " ist nicht gleichbleibend");
      for (const [other, b] of seen) check(differing(tone, b) >= 20, title + " sieht aus wie " + other);
      seen.push([title, tone]);
      if (variants[name]) {
        const plain = pixels(stroke({ ...neutral, nib: "studio" }));
        check(differing(tone, tones(plain)) >= 20, title + " gleicht der Grundspitze");
        check(same(plain, pixels(stroke({ ...neutral, nib: "studio.gibtesnicht" }))), title + ": unbekannter Name");
        check(!variantOf({ ...ink, tip: ink.tip === "Welle" ? "Perlen" : "Welle" }), title + " auf fremder Spitze");
        erased(stroke({ ...neutral, taper: 0.6 }), title);
        check(pixels(finish({ ...t, points: [[200, 60]], tiltWidths: undefined })).some((v, i) => i % 4 < 3 && v < 215), title + ": Punkt unsichtbar");
      }
      // Every variation that is offered changes the picture, and no other.
      for (const key of ["scatter", "sizeJitter", "angleJitter", "hueJitter"]) {
        const offered = stamps(ink) && (key !== "angleJitter" || turns(ink)), moved = stroke({ ...neutral, [key]: 1 }), b = pixels(moved);
        check(!same(a, b) === offered, title + ": " + key);
        if (!offered) continue;
        check(same(b, pixels(stroke(moved.ink))), title + ": " + key + " nicht gleichbleibend");
        erased(moved, title + " mit " + key);
      }
      const ms = Array.from({ length: 7 }, () => {
        const fresh = stroke(ink), start = performance.now();
        pixels(fresh);
        return performance.now() - start;
      });
      times.push([title, ms.sort((a, b) => a - b)[3]]);
    }
    if (!overview) return JSON.stringify({ faults, times });
    const c = new OffscreenCanvas(2080, 2580), k = c.getContext("2d"), colors = ["1F3F7A", "B5452C", "00735C", "5B45AE", "2F3A42", "C47A00", "0F5596", "2F8452"];
    k.fillStyle = "#fff";
    k.fillRect(0, 0, 2080, 2580);
    k.scale(2, 2);
    const plain = ["Tusche", "Bandzug", "Doppelspur", "Borsten", "Kohle", "Kreide", "Lasur", "Airbrush", "Sprühfarbe", "Perlen", "Striche", "Sterne", "Kreuze", "Schraffur", "Licht", "Welle", ...Object.keys(variants)];
    plain.forEach((name, i) => {
      const { title, group, ink } = all.find((b) => b.name === name), x = (i % 4) * 260, y = Math.floor(i / 4) * 128;
      k.fillStyle = "#555";
      k.font = "600 11px -apple-system";
      k.fillText(title + "  ·  " + group, x + 24, y + 18);
      const points = Array.from({ length: 101 }, (_, j) => [x + 32 + j * 2, y + 75 + 21 * Math.sin((j / 68) * 2 * Math.PI)]);
      drawItem(k, finish({ id: name, kind: "Stift", ink: { ...ink, color: colors[i % 8] }, points, tiltWidths: points.map((_, j) => 0.35 + 0.85 * Math.sin((j / 100) * Math.PI)) }), null);
    });
    const bytes = new Uint8Array(await (await c.convertToBlob()).arrayBuffer());
    let text = "";
    for (const b of bytes) text += String.fromCharCode(b);
    return JSON.stringify({ faults, times, picture: btoa(text) });
  }})(${!!process.env.PINSELBILD})`));
  assert.deepEqual(result.faults, []);
  assert.equal(result.times.length, 38);
  t.diagnostic("Strich von 360 pt zeichnen, Median in ms: " + result.times.map(([n, ms]) => n + " " + ms.toFixed(1)).join(", "));
  if (process.env.PINSELBILD) writeFileSync(process.env.PINSELBILD, Buffer.from(result.picture, "base64"));

  // The studio: brushes by group, and only the settings that do something.
  const book = crypto.randomUUID(), page = crypto.randomUUID(), { born } = await p.call("bookOn", { book, title: "Kunst" });
  const push = (id, kind, x) => p.call("push", { book, born, entries: [{ id, kind, base: 0, files: [], body: JSON.stringify(x) }] });
  await push(book, "node", { v: 1, node: { id: book.toUpperCase(), title: "Kunst", kind: "Heft" } });
  await push(page, "page", { v: 1, page: { id: page.toUpperCase(), book: "", name: "Bild", node: book.toUpperCase(), paper: "A4 Hoch", grid: "Blanko", items: [] } });
  await p.js(`location.href='/app/#heft/${book}';location.reload()`);
  // Found and clicked in one step, the reload may still come in between.
  await p.until("(()=>{const e=document.querySelector('.tree .page');e?.click();return !!e})()");
  await p.until("document.querySelector('.tree .page.on')");
  await p.until("document.querySelector('.saved')?.textContent==='Gesichert'");
  await p.js("import('/app/ui.js').then(u=>u.toggleStudio())");
  const sliders = async () => JSON.parse(await p.js("JSON.stringify([...document.querySelectorAll('.slide input[type=range]')].map(i=>i.closest('.slide').querySelector('span').firstChild.textContent))"));
  const pick = async (group, name) => {
    await p.press(group);
    await p.press(name);
    return sliders();
  };
  const always = ["Größe", "Deckkraft", "Abstand", "Verjüngung"], vary = ["Streuung", "Größe variieren", "Winkel variieren", "Farbe variieren"];
  assert.deepEqual(await pick("Malen", "Ölpinsel"), [...always, "Glättung"]);
  assert.deepEqual(await pick("Effekte", "Rauch"), [...always, "Körnung", ...vary.filter((v) => !v.startsWith("Winkel")), "Glättung"]);
  assert.deepEqual(await pick("Muster", "Gras"), [...always, ...vary, "Glättung"]);
  await p.js("(()=>{const i=[...document.querySelectorAll('.slide')].find(l=>l.textContent.startsWith('Streuung')).querySelector('input');i.value=0.5;i.dispatchEvent(new Event('change'))})()");
  await p.shot("pinselstudio");
  const ink = () => p.js("import('/app/tools.js').then(({board:b})=>JSON.stringify([b.inks.Stift.tip,b.inks.Stift.nib,b.inks.Stift.scatter??null]))").then(JSON.parse);
  assert.deepEqual(await ink(), ["Schraffur", "studio.gras", 0.5]);
  assert.equal(await p.js("document.querySelector('.brushes .on').textContent"), "Gras");
  await p.press("Kreuzschraffur");
  assert.deepEqual(await ink(), ["Schraffur", "studio.kreuzschraffur", null]);
  assert.deepEqual(errors, []);
});
