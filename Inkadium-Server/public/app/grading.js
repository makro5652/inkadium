// Marking with a rubric, and a pupil's solution without a name in the class window.
import { isTape, visible } from "./format.js";

const comma = (x) => String(x).replace(".", ",");

// One criterion per line, the highest number of points at its end: "Beobachtung 3".
export function parseRubric(text) {
  return text.split("\n").map((line) => line.trim()).filter(Boolean).map((line) => {
    const found = line.match(/^(.*?[^\s:;=])[\s:;=]+(\d+(?:[.,]\d+)?)$/);
    if (!found) throw Error(`Am Ende der Zeile fehlen die Punkte: „${line}“`);
    return { name: found[1], max: Number(found[2].replace(",", ".")) };
  });
}
export const rubricLines = (list) => (list ?? []).map((c) => c.name + " " + comma(c.max)).join("\n");

export function scoresHTML(scores, esc) {
  if (!scores) return "";
  return "<ul class='scores'>" + scores.map((s) =>
    `<li>${esc(s.name)}: <strong>${s.points === null ? "–" : comma(s.points)}</strong> von ${comma(s.max)}${s.comment ? " · " + esc(s.comment) : ""}</li>`).join("") + "</ul>";
}

export const gridHTML = (rubric, esc) =>
  '<div id="grid">' + rubric.map((c) =>
    `<div class="criterion"><label><span>${esc(c.name)}</span><input data-points inputmode="decimal" maxlength="5" autocomplete="off" aria-label="${esc(c.name)}: Punkte von ${comma(c.max)}"><span>von ${comma(c.max)}</span></label><input data-comment maxlength="500" autocomplete="off" placeholder="Kommentar (optional)" aria-label="${esc(c.name)}: Kommentar"></div>`).join("") +
  '<p>Summe: <output></output></p></div>';

// The fields of the rubric as feedbackDraft reads and fills them. Points stay text until they are sent.
export function scoreGrid(root, rubric) {
  const points = [...root.querySelectorAll("[data-points]")], comments = [...root.querySelectorAll("[data-comment]")];
  const sum = () => {
    const values = points.map((i) => Number(i.value.trim().replace(",", "."))).filter(Number.isFinite);
    root.querySelector("output").textContent = comma(values.reduce((a, b) => a + b, 0)) + " von " + comma(rubric.reduce((a, c) => a + c.max, 0));
  };
  const grid = {
    read: () => rubric.map((c, i) => ({ name: c.name, max: c.max, points: points[i].value, comment: comments[i].value })),
    // By name, so that points survive a changed rubric.
    show(scores) {
      rubric.forEach((c, i) => {
        const s = scores?.find((x) => x.name === c.name);
        points[i].value = s?.points == null || s.points === "" ? "" : comma(s.points);
        comments[i].value = s?.comment ?? "";
      });
      sum();
    },
    lock(on) { for (const input of [...points, ...comments]) input.readOnly = on; },
    oninput: null,
  };
  root.addEventListener("input", () => { sum(); grid.oninput?.(); });
  sum();
  return grid;
}

// Edits the rubric of a task. True if something changed on the server.
export async function editRubric({ api, ask, esc, id }) {
  let { rubric } = await api("page", { id });
  if (rubric === undefined) throw Error("Bewertungsraster gibt es erst mit einem neueren Kursserver.");
  const { templates } = await api("rubricTemplates");
  let text = rubricLines(rubric), error = "";
  for (;;) {
    const asked = ask("Bewertungsraster",
      (error ? `<p class="warn" role="alert">${esc(error)}</p>` : "") +
      "<p>Gilt für alle Kopien dieser Aufgabe. Zurückgegebene Bewertungen bleiben, wie sie sind.</p>" +
      (templates.length ? `<label>Vorlage einsetzen<select name="template"><option value="">–</option>${templates.map((t, i) => `<option value="${i}">${esc(t.name)}</option>`).join("")}</select></label><label class="check"><input type="checkbox" name="drop">Gewählte Vorlage löschen</label>` : "") +
      `<label>Je Zeile ein Kriterium mit Höchstpunkten (leer = kein Raster)<textarea name="lines" rows="7" placeholder="Beobachtung 3&#10;Deutung 4&#10;Fachsprache 2">${esc(text)}</textarea></label>` +
      '<label>Als Vorlage speichern unter (optional)<input name="save" maxlength="80" autocomplete="off"></label>', "Speichern");
    const select = document.querySelector("dialog [name=template]");
    if (select) select.onchange = () => {
      if (select.value !== "") document.querySelector("dialog [name=lines]").value = rubricLines(templates[select.value].criteria);
    };
    const data = await asked;
    if (!data) return false;
    text = data.get("lines");
    try {
      const chosen = data.get("template");
      if (data.get("drop") && chosen) {
        await api("saveRubricTemplate", { name: templates[chosen].name, criteria: null });
        templates.splice(chosen, 1);
        error = "Vorlage gelöscht.";
        continue;
      }
      const criteria = text.trim() ? parseRubric(text) : null;
      const name = data.get("save").trim();
      if (name && criteria) await api("saveRubricTemplate", { name, criteria });
      if (JSON.stringify(criteria) === JSON.stringify(rubric)) return false;
      await api("setRubric", { id, criteria, before: rubric });
      return true;
    } catch (e) {
      if (e.status === 409) ({ rubric } = await api("page", { id }));
      error = e.message;
    }
  }
}

// MARK: Anonymous show. Only a flat picture leaves this tab: no name, title, points or feedback.

const channelName = (user) => "inkadium-anon-" + user;
let channel, shown, bar;

function forget() {
  shown = null;
  bar?.remove();
}
export function endShow() {
  if (!shown) return;
  channel.postMessage({ end: shown.id });
  forget();
}
if (typeof addEventListener === "function") addEventListener("pagehide", () => endShow());

function show(user, picture) {
  // Same tab name as in the notebook app. Opening must happen within the click.
  window.open("/app/#klasse", "notizwerk-klasse");
  if (!channel) {
    channel = new BroadcastChannel(channelName(user));
    // Another course tab that shows something takes over.
    channel.onmessage = ({ data }) => (data.show ? forget() : data.hello && shown && channel.postMessage(shown));
  }
  shown = { show: picture, id: Math.random().toString(36).slice(2) };
  channel.postMessage(shown);
  bar?.remove();
  bar = document.createElement("button");
  bar.type = "button";
  bar.textContent = "Anonym zeigen beenden";
  bar.className = "endShow";
  bar.onclick = endShow;
  document.body.append(bar);
}

// Typed answers belong to the solution, below the sheet.
export function withAnswer(sheet, answer) {
  if (!answer.trim()) return sheet;
  const ctx = sheet.getContext("2d"), font = "36px system-ui", lines = [];
  ctx.font = font;
  for (const part of answer.split("\n")) {
    let line = "";
    for (const word of part.split(" ")) {
      const next = line ? line + " " + word : word;
      if (line && ctx.measureText(next).width > sheet.width - 120) { lines.push(line); line = word; }
      else line = next;
    }
    lines.push(line);
  }
  const all = document.createElement("canvas");
  all.width = sheet.width;
  all.height = sheet.height + Math.min(lines.length, 60) * 48 + 96;
  const out = all.getContext("2d");
  out.fillStyle = "#fff";
  out.fillRect(0, 0, all.width, all.height);
  out.drawImage(sheet, 0, 0);
  out.fillStyle = "#000";
  out.font = font;
  out.textBaseline = "top";
  lines.slice(0, 60).forEach((l, i) => out.fillText(l, 60, sheet.height + 48 + i * 48));
  return all;
}

// The preview shows exactly what the class will see. The covers are painted into the picture only.
export function previewShow(user, sheet) {
  const d = document.createElement("dialog");
  d.className = "anonymous";
  d.setAttribute("aria-label", "Anonym zeigen");
  d.innerHTML = '<h2>Anonym zeigen</h2><p>Genau das sieht die Klasse. Namen auf dem Blatt und die Handschrift können erkennbar sein. Zum Abdecken mit dem Finger, Stift oder der Maus ein Rechteck ziehen.</p><canvas aria-label="Vorschau für die Klasse" role="img" class="preview"></canvas><div class="row"><button type="button" data-a="head">Kopfzeile abdecken</button><button type="button" data-a="back">Letzte Abdeckung entfernen</button><button type="button" data-a="cancel">Abbrechen</button><button type="button" data-a="show" class="primary">Der Klasse zeigen</button></div>';
  const canvas = d.querySelector("canvas"), ctx = canvas.getContext("2d"), covers = [];
  canvas.width = sheet.width;
  canvas.height = sheet.height;
  let start, live;
  const draw = () => {
    ctx.drawImage(sheet, 0, 0);
    ctx.fillStyle = "#222";
    for (const r of live ? [...covers, live] : covers) ctx.fillRect(...r);
  };
  canvas.onpointerdown = (e) => { start = e; canvas.setPointerCapture(e.pointerId); };
  canvas.onpointermove = (e) => {
    if (!start) return;
    // A tap is no cover.
    live = Math.abs(e.clientX - start.clientX) > 3 && Math.abs(e.clientY - start.clientY) > 3 ? coverRect(canvas, start, e) : null;
    draw();
  };
  canvas.onpointerup = canvas.onpointercancel = () => {
    if (live) covers.push(live);
    start = live = null;
    draw();
  };
  d.onclick = (e) => {
    const a = e.target.dataset.a;
    if (a === "head") covers.push([0, 0, canvas.width, canvas.width * 0.12]);
    if (a === "back") covers.pop();
    if (a === "show") show(user, canvas.toDataURL("image/jpeg", 0.9));
    if (a === "show" || a === "cancel") return d.close();
    draw();
  };
  d.onclose = () => d.remove();
  document.body.append(d);
  d.showModal();
  draw();
}

// The dragged rectangle in pixels of the picture, measured inside the border of the preview.
// One screen point wider on every side: rather too much covered than too little.
export function coverRect(canvas, from, to) {
  const b = canvas.getBoundingClientRect();
  const span = (a, z, start, room, size) => {
    const scale = size / room;
    const low = Math.max(0, Math.floor((Math.min(a, z) - start - 1) * scale)), high = Math.min(size, Math.ceil((Math.max(a, z) - start + 1) * scale));
    return [low, high - low];
  };
  const [x, w] = span(from.clientX, to.clientX, b.left + canvas.clientLeft, canvas.clientWidth, canvas.width);
  const [y, h] = span(from.clientY, to.clientY, b.top + canvas.clientTop, canvas.clientHeight, canvas.height);
  return [x, y, w, h];
}

// Hears what course tabs show. Only the end of the shown solution counts.
export function anonState(user, change) {
  const listen = new BroadcastChannel(channelName(user));
  let id = null;
  listen.onmessage = ({ data }) => {
    if (data.show) { id = data.id; change(data.show); }
    else if (data.end && data.end === id) { id = null; change(null); }
  };
  listen.postMessage({ hello: true });
  return { shown: () => id !== null, close: () => listen.close() };
}

// In the class tab: the shown solution lies over everything else. True while it does.
export function classView(user, resume, clear) {
  const img = new Image();
  img.alt = "Anonym gezeigte Lösung";
  img.style.cssText = "position:fixed;inset:0;width:100%;height:100%;object-fit:contain;background:#e3e9ed;z-index:2";
  return anonState(user, (picture) => {
    // Nothing of the own page stays under the solution.
    if (picture) { clear(); img.src = picture; document.body.append(img); }
    else { img.remove(); resume(); }
  }).shown;
}

// What the class tab gets of a page: what is visible there, and of that only what draws it. No title, no
// private objects, no names of hidden layers.
const drawn = ["id", "kind", "box", "points", "ink", "value", "asset", "index", "angle", "sx", "sy", "fill", "role", "layer", "pdfCount", "crop",
  "bold", "italic", "underline", "face", "rich", "textWidth", "formula", "cells", "label", "grain", "tiltWidths", "strokeStart", "strokeLength"];
export function classPage(page) {
  const clean = (items) => items.filter((t) => !t.hidden && visible(page, t)).map((t) => {
    const out = Object.fromEntries(drawn.filter((k) => k in t).map((k) => [k, t[k]])), card = ["Audio", "Link", "Datei"].includes(t.kind);
    if (isTape(t)) delete out.layer;
    // The address behind a title and the file of a card are not drawn.
    if (((card && t.label != null) || t.kind === "Bild" || t.kind === "PDF") && "value" in out) out.value = "";
    if (card && out.asset !== "kurslink") out.asset = "";
    const marks = t.marks?.[t.index];
    if (marks) out.marks = { [t.index]: clean(marks) };
    return out;
  });
  const { id, paper, sheets, grid, tint, off = [] } = page;
  // A hidden layer keeps its place, layers above may be clipped to it.
  const layers = page.layers?.map(({ name, opacity, blend, clip }, i) => ({ name: off.includes(name) ? "\0" + i : name, opacity, blend, clip }));
  return { id, paper, sheets, grid, tint, layers, items: clean(page.items ?? []) };
}
