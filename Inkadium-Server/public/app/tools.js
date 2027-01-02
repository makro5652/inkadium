// Tools, selection and everything that changes the objects of the open page.
import { change, editPage, entries, learn, page, lock, names, rename, state, tree, uid, undo as step } from "./store.js";
import { around, hull, isStroke, isText, make, middle, molecule, shape, shifted, sizes, visible } from "./geo.js";
import { blends, fixed, isMedia, isTape, layerOf, style } from "./format.js";
import { stored, toast } from "./dom.js";
import { newPaper } from "./paper.js";

export const pens = {
  Füller: ["Stift", { color: "000000", width: 2.5, smooth: 35, pressure: true, nib: "fountain" }, "pen"],
  Kugelschreiber: ["Stift", { color: "000000", width: 1.4, smooth: 18, pressure: false, nib: "ball" }, "ball"],
  Bleistift: ["Stift", { color: "515968", width: 1.7, smooth: 8, pressure: true, nib: "pencil" }, "ball"],
  Pinsel: ["Stift", { color: "00877A", width: 5.2, smooth: 52, pressure: true, nib: "brush" }, "brush"],
  Korrekturstift: ["Stift", { color: "D33548", width: 2.2, smooth: 26, pressure: false, nib: "ball" }, "pen"],
  Filzstift: ["Marker", { color: "7743B6", width: 1.9, smooth: 22, pressure: false, nib: "felt" }, "felt"],
  Textmarker: ["Textmarker", { color: "FFCF12", width: 3.3, smooth: 12, pressure: false, nib: "marker" }, "marker"],
};
export const penInk = (name) => ({ end: "00A991", gradient: false, enabled: true, presetTool: pens[name][0], ...pens[name][1] });
export const slot = (tool) => (tool === "Marker" || tool === "Textmarker" ? tool : "Stift");

const saved = stored("notizwerk-app", {});
export const board = {
  tool: "Auswahl", tab: "Zeichnen", layer: "Notizen", erase: "Teilstück", eraserSize: "Mittel", mirror: "Aus", snap: false, recognize: false, warp: 44, side: true, previews: true, theme: "",
  grid: "Punkte", headings: true, penOnly: false, open: {}, pins: [], recent: [], last: {},
  text: { size: 22, face: "System", color: "000000", bold: false, italic: false, underline: false },
  ...saved, erase: "Teilstück", ...newPaper(saved),
  hiddenTools: Array.isArray(saved.hiddenTools) ? saved.hiddenTools : [],
  inks: { Stift: penInk("Füller"), Marker: penInk("Filzstift"), Textmarker: penInk("Textmarker"), ...saved.inks },
  dark: false, privacy: false, focus: false, recording: null, editor: null, playing: null,
};
if (["Laser", "Pipette", "Fläche füllen", "Verformen", "Druckrahmen", "Platz einfügen"].includes(board.tool)) board.tool = "Auswahl";
const temporary = ["dark", "erase", "privacy", "focus", "recording", "editor", "playing"];
export const keepPrefs = () => {
  // A full or locked storage must not stop the work.
  try {
    localStorage.setItem("notizwerk-app", JSON.stringify(Object.fromEntries(Object.entries(board).filter(([k]) => !temporary.includes(k)))));
  } catch {}
};

let hear = () => {}, planned;
export const onRefresh = (f) => (hear = f);
export function refresh() {
  planned ??= requestAnimationFrame(() => {
    planned = null;
    hear();
  });
}
export const selection = new Set();
export const current = () => (state.page ? page(state.page) : null);
export const locked = () => (!current() ? "Keine Seite offen." : board.privacy ? "Im Präsentationsmodus wird nicht geschrieben." : lock(state.page));
export const seen = (p, t) => visible(p, t) && !(board.privacy && t.hidden);
export const free = (p, t) => seen(p, t) && !fixed(p, t);
// Why nothing new can be put on the page, or null.
export const blocked = () => locked() ?? (style(current(), board.layer)?.locked ? `Die Ebene „${board.layer}“ ist gesperrt.` : null);
export const selected = () => current()?.items.filter((t) => selection.has(t.id)) ?? [];
export const select = (ids) => {
  selection.clear();
  for (const id of ids) selection.add(id);
  refresh();
};
// Whole groups are always selected together.
export function grouped(items) {
  const groups = new Set(items.map((t) => t.group).filter(Boolean)), p = current();
  return p.items.filter((t) => items.includes(t) || (t.group && groups.has(t.group) && free(p, t))).map((t) => t.id);
}
export function set(values) {
  Object.assign(board, values);
  keepPrefs();
  refresh();
}
export const finishEdit = () => board.editor?.done();
export function tool(name) {
  finishEdit();
  if (name !== "Auswahl") selection.clear();
  if (!["Pipette"].includes(name)) set({ tool: name });
  else set({ before: board.tool, tool: name });
}
export const ink = () => board.inks[slot(board.tool)];
export function setInk(values) {
  board.inks = { ...board.inks, [slot(board.tool)]: { ...ink(), ...values } };
  if (selection.size) changeItems(selected(), (t) => ({ ...t, ink: { ...t.ink, ...("color" in values ? { color: values.color } : {}), ...("width" in values && !isText(t) ? { width: values.width * factor(t.kind) } : {}) }, ...(isText(t) && t.rich ? recolored(t, values) : {}) }), true);
  set({});
}
let recolored = () => ({});
export const onRecolor = (f) => (recolored = f);
export const factor = (kind) => (kind === "Textmarker" ? 5 : kind === "Marker" ? 2.5 : 1);
export const usePen = (name) => {
  finishEdit();
  selection.clear();
  board.inks = { ...board.inks, [pens[name][0]]: penInk(name) };
  set({ tool: pens[name][0], pen: name });
};

// MARK: Changing the page

export function edit(f, join) {
  const reason = locked();
  if (reason) {
    toast(reason);
    return false;
  }
  editPage(state.page, (p) => f(p), join);
  refresh();
  return true;
}
export const items = (f, join) => edit((p) => ({ ...p, items: f(p.items) }), join);
export function changeItems(list, f, join) {
  const ids = new Set(list.map((t) => t.id));
  return ids.size > 0 && items((all) => all.map((t) => (ids.has(t.id) ? f(t) : t)), join);
}
// During a recording every new object remembers its time.
export const fresh = (t) => {
  if (isTape(t)) return t;
  const { role, recordingID, second, ...rest } = t;
  return { ...rest, layer: board.layer, ...(board.recording?.page === state.page ? { recordingID: board.recording.name, second: (Date.now() - board.recording.start) / 1000 } : {}) };
};
// `always` for what would be lost otherwise, like a recording that has just ended.
export function add(list, { choose = true, join, always } = {}) {
  const reason = !always && blocked();
  if (reason) {
    toast(reason);
    return null;
  }
  const ready = list.map(fresh);
  const done = edit((p) => ({ ...p, ...(p.off?.includes(board.layer) ? { off: p.off.filter((x) => x !== board.layer) } : {}), items: [...p.items, ...ready] }), join);
  if (done && choose) {
    tool("Auswahl");
    select(ready.map((t) => t.id));
  }
  return done ? ready : null;
}
export function removeSelected() {
  if (selection.size && items((all) => all.filter((t) => !selection.has(t.id)))) select([]);
}
export function duplicate(list = selected(), d = 14) {
  add(clones(list).map((t) => shifted(t, d, d)));
}
export function clones(list) {
  const groups = new Map();
  return list.map((t) => ({
    ...t, id: uid(), ...(t.group ? { group: groups.get(t.group) ?? (groups.set(t.group, uid()), groups.get(t.group)) } : {}),
    ...(t.marks ? { marks: Object.fromEntries(Object.entries(t.marks).map(([k, l]) => [k, l.map((m) => ({ ...m, id: uid() }))])) } : {}),
  }));
}
export function nudge(dx, dy) {
  changeItems(selected(), (t) => shifted(t, dx, dy), nudge.last === state.page && Date.now() - nudge.at < 700);
  Object.assign(nudge, { last: state.page, at: Date.now() });
}
export function turn(by) {
  const c = hull(selected()), at = [c[0] + c[2] / 2, c[1] + c[3] / 2];
  changeItems(selected(), (t) => around(t, at, by));
}
export function flip(vertical) {
  const c = hull(selected()), at = [c[0] + c[2] / 2, c[1] + c[3] / 2];
  changeItems(selected(), (t) => {
    const [x, y] = middle(t), n = shifted(t, vertical ? 0 : 2 * (at[0] - x), vertical ? 2 * (at[1] - y) : 0);
    return { ...n, angle: -(t.angle ?? 0), ...(vertical ? { sy: -(t.sy ?? 1) } : { sx: -(t.sx ?? 1) }) };
  });
}
/** One side of the only selected object, the other side and the middle stay. */
export function stretch(wide, factor) {
  const list = selected(), f = Math.min(50, Math.max(0.02, factor));
  if (list.length !== 1 || !(factor > 0)) return;
  changeItems(list, (t) => ({ ...t, ...(wide ? { sx: (t.sx ?? 1) * f } : { sy: (t.sy ?? 1) * f }) }));
}
export const straighten = () => changeItems(selected(), ({ angle, sx, sy, ...t }) => t);
export const group = () => {
  const id = uid();
  changeItems(selected(), (t) => ({ ...t, group: id }));
};
export const ungroup = () => changeItems(selected(), ({ group: _, ...t }) => t);
export const lockItems = () => {
  if (changeItems(selected(), (t) => ({ ...t, locked: true }))) select([]);
};
export function unlockAll() {
  // The sheet of a PDF stays where it is.
  const p = current(), list = p?.items.filter((t) => t.locked && t.kind !== "PDF" && !style(p, layerOf(t))?.locked) ?? [];
  if (list.length) changeItems(list, (t) => ({ ...t, locked: false }));
  toast(list.length ? `${list.length} ${list.length === 1 ? "Objekt" : "Objekte"} entsperrt` : "Nichts gesperrt.");
}
export function hide() {
  const all = selected().every((t) => t.hidden);
  changeItems(selected(), (t) => ({ ...t, hidden: !all }));
}
export function order(where) {
  items((all) => {
    const mine = all.filter((t) => selection.has(t.id)), rest = all.filter((t) => !selection.has(t.id));
    if (where === "front") return [...rest, ...mine];
    if (where === "back") {
      // Not behind the locked sheet of a PDF.
      const n = rest.findIndex((t) => !t.locked);
      return n < 0 ? [...rest, ...mine] : [...rest.slice(0, n), ...mine, ...rest.slice(n)];
    }
    const list = [...all], up = where === "up";
    for (let k = 0; k < list.length; k++) {
      const i = up ? list.length - 1 - k : k, j = up ? i + 1 : i - 1;
      if (list[j] && selection.has(list[i].id) && !selection.has(list[j].id)) [list[i], list[j]] = [list[j], list[i]];
    }
    return list;
  });
}
export const arrangements = ["Links", "Horizontal zentrieren", "Rechts", "Oben", "Vertikal zentrieren", "Unten", "Horizontal verteilen", "Vertikal verteilen"];
export function arrange(how) {
  // A group moves as one.
  const units = [...Map.groupBy(selected(), (t) => t.group ?? t.id).values()].map((l) => ({ l, b: hull(l) }));
  if (units.length < 2) return toast("Wähle mindestens zwei Objekte aus.");
  const all = hull(selected()), k = /^(Links|Horizontal|Rechts)/.test(how) ? 0 : 1, moves = new Map();
  if (how.endsWith("verteilen")) {
    units.sort((a, b) => a.b[k] - b.b[k]);
    const gap = (all[k + 2] - units.reduce((s, u) => s + u.b[k + 2], 0)) / (units.length - 1);
    let at = all[k];
    for (const u of units) {
      for (const t of u.l) moves.set(t.id, at - u.b[k]);
      at += u.b[k + 2] + gap;
    }
  } else
    for (const { l, b } of units) {
      const part = how.endsWith("zentrieren") ? 0.5 : how === "Rechts" || how === "Unten" ? 1 : 0;
      for (const t of l) moves.set(t.id, all[k] + (all[k + 2] - b[k + 2]) * part - b[k]);
    }
  changeItems(selected(), (t) => shifted(t, k ? 0 : moves.get(t.id), k ? moves.get(t.id) : 0));
}
export const eraserSizes = { Klein: 4, Mittel: 10, Groß: 24 };
// On screen. Only the eraser for parts has a size, the others take whatever they touch.
export const eraserRadius = () => (board.erase === "Teilstück" && eraserSizes[board.eraserSize]) || 10;
export const types = { Handschrift: ["Stift", "Marker"], Textmarker: ["Textmarker"], Formen: ["Rechteck", "Ellipse", "Linie", "Pfeil"], Bilder: ["Bild"], Text: ["Text"], Audio: ["Audio"], Tabellen: ["Tabelle"] };
export const erasable = (t) => !isTape(t) && (!board.eraseLayer || layerOf(t) === board.layer) &&
  (["Alles", "Teilstück"].includes(board.erase) ? ["Stift", "Textmarker", "Marker", "Rechteck", "Ellipse", "Linie", "Pfeil"].includes(t.kind) : types[board.erase]?.includes(t.kind));
export function clearType(type, all) {
  let n = 0;
  const list = [];
  for (const id of all ? tree(state.book).treePages() : [state.page]) {
    if (lock(id)) continue;
    const p = page(id), left = p.items.filter((t) => fixed(p, t) || isTape(t) || !types[type].includes(t.kind) || (board.eraseLayer && layerOf(t) !== board.layer));
    n += p.items.length - left.length;
    if (left.length < p.items.length) list.push([id, "page", { ...entries.get(id).body, page: { ...p, items: left } }]);
  }
  if (!n) return toast("Nichts zu entfernen · " + type);
  selection.clear();
  change(state.book, list);
  toast(`${type} · ${n} ${n === 1 ? "Objekt" : "Objekte"} entfernt`, "Widerrufen", () => undo());
}
export let go = () => {};
export const onGo = (f) => (go = f);
export function undo(redo) {
  finishEdit();
  const pages = step(redo);
  selection.clear();
  if (pages?.length && !pages.includes(state.page)) go(pages[0]);
  refresh();
}

// MARK: Layers

const standard = ["Material", "Notizen", "Lösungen"];
// With an order of their own from top to bottom, otherwise by name.
export function layers() {
  const p = current(), all = new Set([...(p?.items ?? []).filter((t) => !isTape(t)).map(layerOf), ...standard, board.layer]);
  return p?.layers ? stack(p).map((l) => l.name).reverse() : [...all].sort((a, b) => a.localeCompare(b, "de"));
}
export const styleOf = (name) => style(current(), name) ?? { name };
// All layers from bottom to top, see layerOrder in Layers.swift.
function stack(p) {
  const names = [...new Set(p.items.filter((t) => !isTape(t)).map(layerOf))], missing = (n) => !names.includes(n);
  if (!p.layers) {
    if (missing("Material")) names.splice(names[0] === background ? 1 : 0, 0, "Material");
    names.push(...["Notizen", "Lösungen"].filter(missing));
  }
  const known = new Set(p.layers?.map((l) => l.name));
  return [...(p.layers ?? []), ...[...new Set([...names, board.layer])].filter((n) => !known.has(n)).map((name) => ({ name }))];
}
const background = "Hintergrund";
// Before the list is written for the first time, as startLayers in Layers.swift: worksheets lie in "Notizen"
// like the notes on them. They must not fade or go with the notes.
export function started(p) {
  let under = true, moved = false;
  const items = p.items.map((t) => {
    const sheet = t.kind === "PDF" && !isMedia(t);
    if (t.locked && ((sheet && !p.layers) || (t.layer == null && (sheet || (under && t.kind === "Bild"))))) {
      moved = true;
      return { ...t, layer: background };
    }
    if (t.role == null && t.kind !== "Druckrahmen" && !sheet) under = false;
    return t;
  });
  if (!moved) return { ...p, layers: stack(p) };
  const off = p.off?.includes("Notizen") && !p.off.includes(background) ? { off: [...p.off, background] } : {};
  const next = { ...p, ...off, items }, list = stack(next);
  return { ...next, layers: p.layers?.some((l) => l.name === background) ? list : [{ name: background }, ...list.filter((l) => l.name !== background)] };
}
// Only what differs from a usual layer is written, like in the app.
export const restyle = (name, values) => {
  if (values.locked) selection.clear();
  return edit((q, p = started(q)) => ({ ...p, layers: p.layers.map((l) => {
    if (l.name !== name) return l;
    const { opacity, blend, locked, clip, ...rest } = { ...l, ...values };
    return { ...rest, ...(opacity != null && opacity !== 1 ? { opacity } : {}), ...(blend && blend !== "Normal" ? { blend } : {}), ...(locked ? { locked } : {}), ...(clip ? { clip } : {}) };
  }) }));
};
export const moveLayer = (name, by) => edit((q) => {
  const p = started(q), list = [...p.layers], i = list.findIndex((l) => l.name === name), j = i + by;
  if (i < 0 || !list[j]) return q;
  [list[i], list[j]] = [list[j], list[i]];
  return { ...p, layers: list };
});
export const newLayer = (name) => {
  set({ layer: name });
  if (current()?.layers && !style(current(), name)) edit(started);
};
export const toLayer = (name) => !styleOf(name).locked && changeItems(selected(), (t) => ({ ...t, layer: name }));
export const fixedName = (name) => standard.includes(name);
export function renameLayer(old, name) {
  if (layers().includes(name)) return toast(`Die Ebene „${name}“ gibt es schon.`);
  const swap = (n) => (n === old ? name : n);
  const done = edit((p) => ({
    ...p, items: p.items.map((t) => (layerOf(t) === old ? { ...t, layer: name } : t)),
    ...(p.off ? { off: p.off.map(swap) } : {}), ...(p.layers ? { layers: p.layers.map((l) => ({ ...l, name: swap(l.name) })) } : {}),
  }));
  if (done && board.layer === old) set({ layer: name });
}
export const blendNames = Object.keys(blends);
export function toggleLayer(name) {
  selection.clear();
  edit((p) => {
    const off = p.off?.includes(name) ? p.off.filter((x) => x !== name) : [...(p.off ?? []), name];
    if (off.includes(board.layer)) set({ layer: layers().find((l) => !off.includes(l)) ?? "Neue Notizen" });
    return { ...p, off };
  });
}

// MARK: Clipboard

let clip = [];
export function copy(cut) {
  if (!selection.size) return false;
  clip = structuredClone(selected());
  // Between tabs and as text for other programs.
  localStorage.setItem("notizwerk-ablage", JSON.stringify({ items: clip, names: clip.flatMap((t) => (names.has(t.asset) ? [[t.asset, names.get(t.asset)]] : [])) }));
  if (cut) removeSelected();
  return clipText();
}
export const clipText = () => {
  try {
    return JSON.parse(localStorage.getItem("notizwerk-ablage")).items.filter((t) => t.value).map((t) => t.value).join("\n") || "Inkadium";
  } catch {
    return null;
  }
};
export function pasteItems(at) {
  let list = clip;
  try {
    const c = JSON.parse(localStorage.getItem("notizwerk-ablage"));
    for (const [n, hash] of c.names) if (!names.has(n)) learn(n, hash);
    list = c.items;
  } catch {}
  if (!list.length) return false;
  const b = hull(list), [x, y] = at ?? [b[0] + b[2] / 2 + 14, b[1] + b[3] / 2 + 14];
  add(clones(list).map((t) => shifted({ ...t, locked: false }, x - b[0] - b[2] / 2, y - b[1] - b[3] / 2)));
  return true;
}

// MARK: New pages

export const dateText = (now = new Date()) => {
  const f = (o) => now.toLocaleDateString("de-DE", o);
  return `${f({ weekday: "long" })}, ${now.getDate()}. ${f({ month: "long" })} ${now.getFullYear()}`;
};
export function sheetFor(node, { name, paper = board.paper, sheets = board.sheets, grid = board.grid, tint } = {}) {
  const width = sizes[paper === "Endlos" ? "A4 Hoch" : paper][0] - 80, date = dateText();
  return {
    id: uid(), book: "", name: name || date, node: node?.toUpperCase(), paper, grid, ...(paper !== "Endlos" && sheets > 1 ? { sheets } : {}), ...(tint ? { tint } : {}),
    items: !board.headings ? [] : [
      make("Text", [[40, 30], [width, 17]], { ink: { width: 12 }, role: "title", bold: true, textWidth: width, value: name ?? "" }),
      make("Text", [[40, 55], [Math.min(width, 240), 11]], { ink: { width: 9, color: "5F6875" }, role: "date", value: date }),
    ],
  };
}
export const titleOf = (p) => p.items.find((t) => t.role === "title");
// The date moves out of the way of a long title.
export function dateBelow(list) {
  const t = list.find((x) => x.role === "title");
  return list.map((d) => {
    if (d.role !== "date" || !t) return d;
    const low_ = t.box[0][1] + t.box[1][1], y = d.box[0][1];
    return y < low_ + 8 && y + d.box[1][1] > t.box[0][1] ? { ...d, box: [[d.box[0][0], low_ + 8], d.box[1]] } : d;
  });
}
export function renamePage(id, name, measure) {
  rename(id, name, (p) => {
    const t = titleOf(p);
    if (!t || t.value === name) return p;
    const { rich, ...plain } = t;
    return { ...p, items: dateBelow(p.items.map((x) => (x === t ? measure({ ...plain, value: name }) : x))) };
  });
}

// MARK: Shapes put on the sheet by a button

export const shapeInk = () => {
  const { tip, nib, presetTool, texture, taper, spacing, pressure, ...plain } = board.inks.Stift;
  return plain;
};
export const noteColors = [["Gelb", "FFE98A"], ["Rosa", "F9C6DC"], ["Grün", "C4EBB0"], ["Blau", "BFE3F5"], ["Orange", "FFD3A1"]];
// A coloured card and a text above it, held together as a group.
export function stickyNote([x, y], color) {
  const group = uid();
  add([make("Rechteck", [[x - 85, y - 85], [170, 170]], { group, fill: color, ink: { color, width: 1 } }),
    make("Text", [[x - 73, y - 73], [146, 28]], { group, value: "Notiz", textWidth: 146, ink: { color: "101820", width: 18 } })]);
}
export function growNote(list, before, text, page) {
  if (!text.group || !isText(text) || before.box[1][1] === text.box[1][1]) return list;
  const group = list.filter((t) => t.group === text.group);
  if (group.length !== 2 || group.some((t) => t.angle || (t.sx ?? 1) !== 1 || (t.sy ?? 1) !== 1)) return list;
  const card = group.find((t) => t.kind === "Rechteck" && t.fill);
  if (!card || fixed(page, card)) return list;
  const [[x, y], [w, h]] = card.box, [[left, top], [width, height]] = before.box;
  if (left < x || top < y || left + width > x + w || top + height > y + h) return list;
  const needed = text.box[1][1] + 2 * (top - y);
  return needed > h ? list.map((t) => t === card ? { ...card, box: [card.box[0], [w, needed]] } : t) : list;
}
export function place(name, at) {
  const k = shapeInk(), group_ = uid();
  if (["Raute", "Parallelogramm", "Koordinatensystem"].includes(name)) {
    const l = shape(name, at, k);
    return add(l.length > 1 ? l.map((t) => ({ ...t, group: group_ })) : l);
  }
  add(molecule(name, at, k));
}
