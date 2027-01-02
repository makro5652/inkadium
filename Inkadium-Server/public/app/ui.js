import { artOf, penArt } from "./penart.js";
import * as W from "./workspace.js";
// The frame around the sheet: top bar, tool row, notebooks, tree and floating bars.
import { $, ask, btn, colorDot, colors, confirmed, drop, guard, h, icon, menu, pop, say, toast } from "./dom.js";
import * as S from "./store.js";
import * as T from "./tools.js";
import * as V from "./canvas.js";
import * as I from "./insert.js";
import * as P from "./panels.js";
import { faces, format, looks, sizes, textBar, sized } from "./write.js";
import { editFormula, studio } from "./studio.js";
import { layerOf, style } from "./format.js";
import { media } from "./media.js";
import * as g from "./geo.js";
import * as B from "./bars.js";
import { resizable } from "./resize.js";
import { convert, formats, sheetsFor } from "./paper.js";
const { board, selection } = T;
const { state } = S;
let directory = false, studioOpen = false, starOnly = false, query = "", renaming = null;

const shapes = ["Linie", "Pfeil", "Rechteck", "Ellipse", "Dreieck", "Quadrat", "Fünfeck", "Sechseck"];
export const signOut = guard(async () => {
  T.finishEdit();
  await S.signOut();
  location.assign("/");
});

// MARK: Pages and notebooks

export function go(id) {
  if (!S.page(id)) return;
  T.finishEdit();
  const book = S.entries.get(id).book, other = state.page !== id;
  selection.clear();
  Object.assign(state, { book, page: id });
  W.visit(id);
  board.last = { ...board.last, [book]: id };
  board.recent = [book, ...board.recent.filter((b) => b !== book)].slice(0, 5);
  T.keepPrefs();
  directory = false;
  // Another page starts with the hand, so that the first touch does not write.
  if (other) T.tool("Hand"), V.show(id);
  for (const n of S.tree(book).chain(S.page(id).node?.toLowerCase())) if (n.id !== book) board.open[n.id] = true;
  T.refresh();
  if (other) requestAnimationFrame(() => $(".tree .page.on")?.scrollIntoView({ block: "nearest" }));
}
T.onGo(go);
export function openBook(id) {
  if (!S.entries.get(id)?.body) return;
  const pages = S.tree(id).treePages(), last = board.last[id];
  if (pages.length) return go(pages.includes(last) ? last : pages[0]);
  T.finishEdit();
  Object.assign(state, { book: id, page: null });
  directory = false;
  T.refresh();
}
export function neighbor(d) {
  const l = S.tree(state.book).treePages(), id = l[l.indexOf(state.page) + d];
  if (id) go(id);
}
const place = () => (S.tree(state.book).nodes.has(S.low(T.current()?.node)) ? S.low(T.current().node) : state.book);
export const newPage = guard((node = place(), more) => {
  if (!S.mayWrite()) throw Error("Mit diesem Tarif lassen sich Hefte im Browser nur ansehen.");
  if (!state.book) return newBook();
  T.finishEdit();
  const same = node === S.low(T.current()?.node);
  go(S.addPage(T.sheetFor(node, more), same ? state.page : undefined));
});
const newSubpage = guard((id) => {
  T.finishEdit();
  const t = S.tree(state.book), last = t.order.filter((x) => t.above(x).includes(id)).at(-1) ?? id;
  for (const x of [id, ...t.above(id)]) board.open[x] = true;
  go(S.addPage({ ...T.sheetFor(S.page(id).node), parent: id.toUpperCase() }, last));
});
const nest = (id, parent) => {
  if (parent) board.open[parent] = true;
  S.nest(id, parent);
  T.refresh();
};
export const newBook = guard(async () => {
  if (!S.mayWrite()) throw Error("Mit diesem Tarif lassen sich Hefte im Browser nur ansehen.");
  const name = await ask("Neues Heft", "", { action: "Anlegen", hint: "Name des Hefts" });
  if (!name?.trim()) return;
  const id = await S.addBook(name.trim(), T.sheetFor(null));
  openBook(id);
});
const add = (kind, parent) => {
  const id = S.addNode(kind, kind === "Ordner" ? "Neuer Ordner" : "Neuer Abschnitt", parent);
  board.open[parent] = board.open[id] = true;
  renaming = id;
  T.refresh();
};
const holder = () => {
  // A section holds pages only.
  const t = S.tree(state.book), n = t.nodes.get(place());
  return n.kind === "Abschnitt" ? n.parent : n.id;
};
const trash = guard(async (id) => {
  if (!S.mayWrite()) throw Error("Mit diesem Tarif lassen sich Hefte im Browser nur ansehen.");
  const name = S.title(id), kind = S.entries.get(id).body.node?.kind ?? "Seite", book = id === state.book || S.entries.get(id).body.node?.kind === "Heft";
  if (book && !(await confirmed("Heft löschen", `„${name}“ verschwindet auf allen Geräten und liegt 30 Tage im Archiv dieses Browsers.`, "Löschen", true))) return;
  T.finishEdit();
  const list = S.tree(S.entries.get(id).book).treePages(), i = list.indexOf(state.page);
  const record = await S.remove(id);
  if (!S.page(state.page)) {
    const next = !book && S.tree(state.book).treePages()[Math.max(0, i - 1)];
    state.page = null;
    if (next) go(next);
    else if (book) (state.book = null), (S.library()[0] && openBook(S.library()[0]));
  }
  T.refresh();
  toast(`${kind} „${name}“ liegt im Archiv`, "Widerrufen", () => T.undo());
  return record;
});
function moveMenu(id) {
  const t = S.tree(state.book), isPage = !!S.page(id);
  const own = [...t.nodes.values()].filter((n) => S.canMove(id, n.id)).sort((a, b) => t.order.indexOf(a.id) - t.order.indexOf(b.id));
  const depth = (n) => "   ".repeat(t.chain(n.id).length - 1);
  const list = own.map((n) => [depth(n) + n.title, () => S.move(id, n.id) && ((board.open[n.id] = true), T.refresh())]);
  const others = isPage ? S.library().filter((b) => b !== state.book).map((b) => [S.title(b), () => go(S.movePageTo(id, b, b))]) : [];
  return [...list, ...(others.length ? ["-", "In ein anderes Heft", ...others] : [])];
}
function rowMenu(anchor, id) {
  const p = S.page(id), n = S.entries.get(id).body.node, t = S.tree(state.book), write = S.mayWrite(), off = { disabled: !write };
  const parent = p ? S.low(p.node) : t.nodes.get(id)?.parent;
  menu(anchor, [
    ["Umbenennen", () => ((renaming = id), T.refresh()), off],
    ...(p ? [
      [p.star ? "Favorit entfernen" : "Favorit", () => S.editPage(id, (s) => ({ ...s, star: !s.star })), { icon: "star", ...off }],
      ["Neue Seite darunter", () => newPage(t.nodes.has(parent) ? parent : state.book), off],
      !p.course && ["Neue Unterseite", () => newSubpage(id), off],
      S.pageAbove(id) && [`Zur Unterseite von „${S.title(S.pageAbove(id))}“ machen`, () => nest(id, S.pageAbove(id)), off],
      t.level(id) > 0 && ["Eine Ebene höher", () => nest(id, t.above(id)[1]), off],
    ] : [
      ["Neue Seite", () => newPage(id), { icon: "page", ...off }],
      n.kind !== "Abschnitt" && ["Neuer Abschnitt", () => add("Abschnitt", id), { icon: "section", ...off }],
      n.kind !== "Abschnitt" && ["Neuer Ordner", () => add("Ordner", id), { icon: "folder", ...off }],
      ["Farbe …", () => colors(anchor, S.colorOf(id), (c) => S.paintNode(id, c)), off],
    ]),
    "-",
    ["Duplizieren", () => {
      const first = S.duplicate(id);
      if (S.page(first)) go(first);
    }, { icon: "copy", ...off, disabled: !write || n?.kind === "Heft" }],
    n?.kind !== "Heft" && ["Nach oben", () => (S.shift(id, -1), T.refresh()), { icon: "up", ...off }],
    n?.kind !== "Heft" && ["Nach unten", () => (S.shift(id, 1), T.refresh()), { icon: "down", ...off }],
    n?.kind !== "Heft" && ["Verschieben nach", moveMenu(id), off],
    "-",
    ["Löschen", () => trash(id), { danger: true, icon: "trash", ...off }],
  ]);
}

// MARK: Rename inside the row

function nameField(id) {
  let over = false;
  const save = () => {
    if (over) return;
    over = true;
    renaming = null;
    const v = input.value.trim().slice(0, 150);
    if (v && v !== S.title(id)) S.page(id) ? T.renamePage(id, v, sized) : S.rename(id, v);
    treeKey = "";
    T.refresh();
  };
  const input = h("input", { class: "name", value: S.title(id), "aria-label": "Name", onblur: save, onclick: (e) => e.stopPropagation(), onkeydown: (e) => {
    e.stopPropagation();
    if (e.key === "Enter") save();
    if (e.key === "Escape") (over = true), (renaming = null), (treeKey = ""), T.refresh();
  } });
  requestAnimationFrame(() => (input.focus(), input.select()));
  return input;
}

// MARK: Tree

let treeKey = "", dragged = null;
const pictures = new Map(); // page id -> {page, canvas}
let painting;
function paintThumbs() {
  clearTimeout(painting);
  painting = setTimeout(async () => {
    for (const slot of document.querySelectorAll(".tree .thumb")) {
      const id = slot.dataset.id, p = S.page(id), old = pictures.get(id), r = slot.getBoundingClientRect();
      if (!p || r.bottom < -200 || r.top > innerHeight + 200 || (old?.page === p && slot.firstChild === old.canvas)) continue;
      if (old?.page !== p) {
        await media.all(p, P.pageArea(p));
        if (V.busy() || board.editor) return paintThumbs();
        pictures.set(id, { page: p, canvas: P.thumb(p, 82) });
        await new Promise((ok) => setTimeout(ok));
      }
      slot.replaceChildren(pictures.get(id).canvas);
    }
  }, 350);
}
function drawTree() {
  const root = $(".tree");
  if (!state.book) return root.replaceChildren();
  const t = S.tree(state.book), searching = query.trim() || starOnly;
  const key = searching ? "?" + query + starOnly + Math.random() : JSON.stringify([state.book, state.page, renaming, board.previews, t.order.map((id) => (t.nodes.has(id) ? [id, t.nodes.get(id).title, t.nodes.get(id).parent, S.colorOf(id), !!board.open[id]] : [id, S.page(id).name, S.page(id).node, S.page(id).parent, board.open[id]]))]);
  if (key === treeKey) return paintThumbs();
  if (document.activeElement?.matches(".tree .name")) return;
  treeKey = key;
  if (searching) {
    const found = P.search(query, { star: starOnly });
    root.replaceChildren(...found.map((f) => h("button", { type: "button", class: "found" + (f.id === state.page ? " on" : ""), onclick: () => P.reveal(f.id, query) }, h("b", {}, f.name), h("small", {}, S.title(f.book) + (query ? " · " + f.part : "")))), ...(found.length ? [] : [h("p", { class: "dim" }, starOnly && !query ? "Noch keine Favoriten." : "Nichts gefunden.")]));
    return;
  }
  const numbers = new Map(t.treePages().map((id, i) => [id, String(i + 1).padStart(2, "0")]));
  const active = (id, run) => ({
    tabIndex: 0, role: "treeitem", draggable: S.mayWrite() && renaming !== id, onclick: run,
    ondblclick: () => S.mayWrite() && ((renaming = id), T.refresh()),
    onkeydown: (e) => {
      const rows = [...root.querySelectorAll("[role=treeitem]")], i = rows.indexOf(e.currentTarget);
      if (e.target !== e.currentTarget) return;
      if (e.key === "Enter" || e.key === " ") e.preventDefault(), run();
      else if (e.key === "F2") (renaming = id), T.refresh();
      else if (e.key === "ArrowDown") e.preventDefault(), rows[i + 1]?.focus();
      else if (e.key === "ArrowUp") e.preventDefault(), rows[i - 1]?.focus();
      else if (e.key === "Delete" || e.key === "Backspace") e.preventDefault(), trash(id);
      else return;
      e.stopPropagation();
    },
    oncontextmenu: (e) => (e.preventDefault(), rowMenu({ getBoundingClientRect: () => new DOMRect(e.clientX, e.clientY, 0, 0) }, id)),
    ondragstart: (e) => ((dragged = id), e.dataTransfer.setData("text/plain", S.title(id)), (e.dataTransfer.effectAllowed = "move")),
    ondragend: () => ((dragged = null), root.querySelectorAll(".into,.before").forEach((x) => x.classList.remove("into", "before"))),
    ondragover: (e) => {
      if (!dragged || dragged === id) return;
      const low = e.clientY - e.currentTarget.getBoundingClientRect().top > 11, page = S.page(id);
      const into = page
        ? low && S.page(dragged) && !page.course && !S.page(dragged).course && !t.above(id).includes(dragged)
        : (S.page(dragged) || low) && S.canMove(dragged, id);
      if (!into && !beside(dragged, id)) return;
      e.preventDefault();
      e.currentTarget.classList.toggle("into", !!into);
      e.currentTarget.classList.toggle("before", !into);
    },
    ondragleave: (e) => e.currentTarget.classList.remove("into", "before"),
    ondrop: (e) => {
      e.preventDefault();
      if (!dragged) return;
      if (e.currentTarget.classList.contains("into")) S.move(dragged, S.page(id) ? home(id) : id, undefined, S.page(id) && id), (board.open[id] = true);
      else if (beside(dragged, id)) S.move(dragged, S.page(id) ? home(id) : t.nodes.get(id).parent, id);
      T.refresh();
    },
  });
  const home = (id) => (t.nodes.has(S.low(S.page(id).node)) ? S.low(S.page(id).node) : state.book);
  const beside = (a, b) => !!S.page(a) === !!S.page(b) && S.canMove(a, S.page(b) ? home(b) : t.nodes.get(b).parent);
  const more = (id) => btn("more", "Mehr zu " + S.title(id), (e) => (e.stopPropagation(), rowMenu(e.currentTarget, id)), { cls: "more" });
  const pageRow = (id, depth) => {
    if (t.above(id).some((x) => board.open[x] === false)) return null;
    const p = S.page(id), on = id === state.page, open = board.open[id] !== false;
    const fold = (e) => (e.stopPropagation(), (board.open = { ...board.open, [id]: !open }), T.keepPrefs(), T.refresh());
    return h("div", { class: "page" + (on ? " on" : "") + (board.previews ? "" : " flat"), style: { marginLeft: (depth + 2 * Math.min(t.level(id), 5)) * 11 + "px" }, "aria-selected": String(on), ...active(id, () => (go(id), narrow() && T.set({ side: false }))) },
      t.subpages(id).length > 0 && h("button", { type: "button", class: "arrow" + (open ? " open" : ""), "aria-expanded": String(open), "aria-label": "Unterseiten von " + p.name, onclick: fold }, icon("right")),
      board.previews && h("div", { class: "thumb", "data-id": id }), h("div", { class: "what" }, h("small", {}, numbers.get(id)), renaming === id ? nameField(id) : h("b", {}, p.name)),
      more(id));
  };
  const nodeRow = (id, depth) => {
    const n = t.nodes.get(id), open = !!board.open[id], toggle = () => ((board.open = { ...board.open, [id]: !open }), T.keepPrefs(), T.refresh());
    return [
      h("div", { class: "node" + (id === place() ? " here" : ""), style: { marginLeft: depth * 11 + "px" }, "aria-expanded": String(open), ...active(id, toggle) },
        h("i", { class: "arrow" + (open ? " open" : "") }, icon("right")), h("i", { style: { color: "#" + S.colorOf(id) } }, icon(n.kind === "Ordner" ? "folder" : "section")), renaming === id ? nameField(id) : h("b", {}, n.title), h("small", {}, t.treePages(id).length), more(id)),
      open && [t.pages(id).map((x) => pageRow(x, depth + 1)), t.children(id).map((x) => nodeRow(x, depth + 1))],
    ];
  };
  const top = root.scrollTop;
  root.replaceChildren(...[t.pages(state.book).map((id) => pageRow(id, 0)), t.children(state.book).map((id) => nodeRow(id, 0))].flat(Infinity).filter(Boolean));
  root.scrollTop = top;
  for (const slot of root.querySelectorAll(".thumb")) if (pictures.has(slot.dataset.id)) slot.append(pictures.get(slot.dataset.id).canvas);
  paintThumbs();
}

// MARK: Columns on the left

const letters = (name) => {
  const w = name.trim().split(/\s+/);
  return (w.length > 1 ? w[0][0] + w[1][0] : name.trim().slice(0, 2)).toUpperCase() || "?";
};
const badge = (id, small) => h("span", { class: "badge" + (small ? " small" : ""), style: { background: "#" + S.colorOf(id) }, "aria-hidden": "true" }, letters(S.title(id)));
export const narrow = () => innerWidth < 860;
export function showBooks() {
  T.finishEdit();
  directory = !directory || !board.side;
  T.set({ side: true });
}
function drawRail() {
  const list = [...new Set([...board.pins, ...board.recent, state.book])].filter((id) => S.entries.get(id)?.body).slice(0, 12);
  $(".rail").replaceChildren(
    btn("book", "Alle Hefte", showBooks, { text: "Hefte", cls: "books", on: directory }), icon("clock"),
    ...list.map((id) => h("button", { type: "button", class: id === state.book ? "on" : "", title: S.title(id), "aria-label": S.title(id), onclick: () => openBook(id) }, badge(id))),
    h("span", { class: "gap" }), btn("plus", "Neues Heft", newBook, { cls: "plus" }));
}
function drawSide() {
  const side = $(".side");
  side.hidden = !board.side || board.focus || board.privacy;
  $(".veil").hidden = side.hidden || !narrow();
  if (side.hidden) return;
  $(".directory", side).hidden = !directory && !!state.book;
  $(".outline", side).hidden = directory || !state.book;
  if (directory || !state.book) return drawDirectory();
  // Pages with subpages are open until somebody folds them, sections are not.
  const foldAll = (on) => T.set({ open: { ...board.open, ...Object.fromEntries([...t.nodes.keys(), ...t.treePages().filter((id) => t.subpages(id).length)].map((k) => [k, on])) } });
  const t = S.tree(state.book), n = t.treePages().length, pinned = board.pins.includes(state.book);
  $(".bookhead").replaceChildren(...[
    h("button", { type: "button", class: "title", onclick: (e) => rowMenuBook(e.currentTarget) }, h("i", { class: "round", style: { background: "#" + S.colorOf(state.book) } }), renaming === state.book ? nameField(state.book) : h("b", {}, S.title(state.book)), icon("down")),
    (narrow() || board.rail === false) && btn("book", "Alle Hefte", showBooks), btn("pin", pinned ? "Heft lösen" : "Heft anheften", () => T.set({ pins: pinned ? board.pins.filter((x) => x !== state.book) : [...board.pins, state.book] }), { on: pinned }),
    btn("left", "Spalte einklappen", () => T.set({ side: false }))].filter(Boolean));
  $(".starfilter").classList.toggle("on", starOnly);
  const foldable = !query.trim() && !starOnly && (t.nodes.size > 1 || t.treePages().some((id) => t.subpages(id).length));
  const head = $(".treehead"), at = [...head.children].indexOf(document.activeElement);
  head.replaceChildren(...[
    drop("Gliedern", () => [["Neuer Abschnitt", () => add("Abschnitt", holder()), { icon: "section", disabled: !S.mayWrite() }], ["Neuer Ordner", () => add("Ordner", holder()), { icon: "folder", disabled: !S.mayWrite() }], "-", ["Alle ausklappen", () => foldAll(true), { disabled: !foldable }], ["Alle einklappen", () => foldAll(false), { disabled: !foldable }]], { class: "drop plain" }),
    h("small", { class: "dim" }, n === 1 ? "1 Seite" : n + " Seiten"), h("span", { class: "gap" }), foldable && btn("fold", "Alle einklappen", () => foldAll(false), { cls: "plain" }), btn("bullets", board.previews ? "Als Liste zeigen" : "Mit Vorschau zeigen", () => T.set({ previews: !board.previews }), { text: board.previews ? "Liste" : "Vorschau", cls: "plain" })].filter(Boolean));
  if (at >= 0) head.children[at]?.focus({ preventScroll: true });
  drawTree();
}
const rowMenuBook = (a) => rowMenu(a, state.book);
let bookQuery = "";
function drawDirectory() {
  const list = $(".directory .list"), all = S.library().filter((id) => S.title(id).toLowerCase().includes(bookQuery.toLowerCase())), l = state.license;
  $(".directory h2").replaceChildren("Notizhefte ", h("small", { class: "dim" }, l?.books != null ? `${S.library().length} von ${l.books}` : String(S.library().length)));
  $(".directory .icon").hidden = !state.book;
  if (list.contains(document.activeElement) && document.activeElement.matches("input")) return;
  list.replaceChildren(...all.sort((a, b) => board.pins.includes(b) - board.pins.includes(a)).map((id) => {
    const n = S.tree(id).treePages().length, pinned = board.pins.includes(id);
    return h("div", { class: "line" + (id === state.book ? " on" : "") },
      h("button", { type: "button", class: "open", onclick: () => (openBook(id), narrow() && T.set({ side: true })), oncontextmenu: (e) => (e.preventDefault(), openBook(id), rowMenuBook(e.currentTarget)) }, badge(id, true), h("span", {}, h("b", {}, S.title(id)), h("small", {}, n === 1 ? "1 Seite" : n + " Seiten"))),
      btn("pin", pinned ? "Lösen" : "Anheften", () => T.set({ pins: pinned ? board.pins.filter((x) => x !== id) : [...board.pins, id] }), { on: pinned }));
  }), ...(all.length ? [] : [h("p", { class: "dim" }, bookQuery ? "Kein Heft gefunden." : "Noch kein Heft. Lege eines an oder schalte in der App den Abgleich für ein Heft ein.")]));
}

// MARK: Top bar and tool row

const tabs = () => [["Start", "home"], ["Einfügen", "plus"], ["Zeichnen", "pen"], ["Ansicht", "eye"]].map(([n, i]) => btn(i, n, () => T.set({ tab: n }), { text: n, on: board.tab === n, cls: "tab" }));
function topButtons() {
  const p = T.current(), u = S.past.length > 0 || board.editor, r = S.future.length > 0;
  return [btn("home", "Startseite", W.home), btn("undo", "Zurück", () => T.undo(), { disabled: !u }), btn("redo", "Vor", () => T.undo(true), { disabled: !r }), btn("search", "Suche", P.openSearch, { cls: "opt" }),
    btn("people", "Präsentationsmodus", () => privacy(true), { cls: "opt", disabled: !p }), btn("more", "Weitere Funktionen", (e) => moreMenu(e.currentTarget), { text: "Mehr", cls: "named" })];
}

function drawTop() {
  const p = T.current(), t = state.book && S.tree(state.book), chain = p ? t.chain(place()).map((n) => n.title) : [];
  $(".path").replaceChildren(h("small", {}, chain.join(" › ") || "Inkadium"), h("b", {}, p?.name ?? "Keine Seite"));
  document.title = (p?.name ? p.name + " · " : "") + "Inkadium";
  $(".tabsrow").replaceChildren(...B.apply("reiter", tabs()).shown);
  $(".topright").replaceChildren(...B.apply("oben", topButtons()).shown);
  const s = $(".saved");
  s.textContent = state.status;
  s.className = "saved" + (state.failed || state.warning ? " bad" : "");
  s.title = state.warning || state.failed?.message || "Konto und Synchronisation";
}
export function privacy(on) {
  T.finishEdit();
  selection.clear();
  if (on) $(".reference")?.remove(); board.privacy = on;
  if (!on) board.dark = false;
  T.refresh();
  V.redraw();
}
function moreMenu(a) {
  const p = !!T.current(), off = { disabled: !p }, hidden = B.hiddenEntries(a);
  menu(a, [
    ["Startseite", W.home], ["Befehlssuche", W.commands], ["Suche", P.openSearch, { icon: "search" }], ["Übersicht", P.overview, { icon: "grid", disabled: !state.book }], ["Präsentationsmodus", () => privacy(true), { icon: "people", ...off }], ["Präsentationsmodus in eigenem Tab", () => window.open("/app/#klasse", "notizwerk-klasse"), { icon: "screen", ...off }], W.visible("courses") && ["Kurse", () => location.assign("/"), { icon: "home" }], "-",
    ["Exportieren", [["Seite als PDF", () => P.exportPDF(), off], ["Heft als PDF", () => P.exportPDF(true), off], ["Seite als Bild", P.exportPNG, off], ["Text der Seite", P.exportText, off]]],
    ["Drucken", [["Diese Seite", () => P.print(), off], ["Ganzes Heft", () => P.print(true), off]]], "-",
    ["Vorlagen …", () => P.templates(a), { icon: "copy", ...off }], ["Versionen …", () => P.versions(a), { icon: "clock", ...off }], ["Archiv …", P.openArchive, { icon: "archive" }], W.visible("cards") && ["Lernkarten", P.study, { icon: "cards", disabled: !state.book }], "-",
    ["Leisten anpassen …", bars, { icon: "grid" }], hidden.length > 0 && ["Ausgeblendete Einträge", hidden],
    ["Timer", () => timerMenu(a), { icon: "timer" }], ["Objekte entsperren", T.unlockAll, { icon: "unlock", ...off }], ["Kurzbefehle", P.help, { icon: "help" }], ["Konto und Synchronisation", () => P.account(signOut), { icon: "sync" }],
  ]);
}
const line = () => h("hr");
const toolBtn = (name, i, label = name) => btn(i, label, () => T.tool(name), { on: board.tool === name });
// The pen shows its kind and colour. The felt pen shares the button of the pen.
const penBtn = (name) => {
  const kind = name === "Stift" && board.tool === "Marker" ? "Marker" : name, on = board.tool === kind, ink = board.inks[kind];
  return btn(penArt(artOf(kind, ink), ink.color, on), name, () => T.tool(kind), { on });
};
const swatch = () => colorDot("Farbe", T.ink().color, (color) => T.setInk({ color }));
function widthRow() {
  const v = T.ink().width, out = h("output", {}, v.toFixed(1).replace(".", ",") + " pt");
  // Equal steps change the width by equal ratios.
  return h("span", { class: "range", "data-key": "Strichbreite" }, h("input", { type: "range", class: "width", "aria-label": "Strichbreite", min: Math.log(0.5), max: Math.log(96), step: 0.01, value: Math.log(v), oninput: (e) => (out.textContent = Math.exp(+e.target.value).toFixed(1).replace(".", ",") + " pt"), onchange: (e) => T.setInk({ width: Math.round(Math.exp(+e.target.value) * 10) / 10 }) }), out);
}
const spotTool = (n) => () => T.tool(n);
const insertMenu = (a) => menu(a, [["Haftnotiz", T.noteColors.map(([n, c]) => [n, () => T.stickyNote(V.spot(), c)]), { icon: "page" }], ["Bild", I.choosePicture, { icon: "image" }], ["PDF", I.choosePDF, { icon: "pdf" }], ["Datei", I.chooseFile, { icon: "clip" }], ["Tabelle", () => I.newTable(V.spot()), { icon: "table" }], ["Link", I.insertLink, { icon: "link" }], ["Formel", () => editFormula(), { icon: "formula" }], ["Sticker", () => I.stickers(a), { icon: "smile" }], [board.recording ? "Aufnahme beenden" : "Aufnahme", I.record, { icon: "mic" }]]);
const shapeMenu = (a) => menu(a, [...shapes.map((n) => [n, spotTool(n), { checked: board.tool === n, icon: n }]), "-", ...["Raute", "Parallelogramm", "Koordinatensystem"].map((n) => [n, () => T.place(n, V.spot()), { icon: n }]), ["Chemie", g.chemistry.map((n) => [n, () => T.place(n, V.spot())])], "-", ["Auch ohne Stillhalten erkennen", () => T.set({ recognize: !board.recognize }), { checked: board.recognize }]]);
function eraserMenu(a) {
  menu(a, ["Radierer", ...["Teilstück", "Alles", "Handschrift", "Textmarker", "Formen"].map((n) => [n, () => (T.set({ erase: n }), T.tool("Radierer")), { checked: board.erase === n }]), "Größe für Teilstück", ...Object.keys(T.eraserSizes).map((n) => [n, () => (T.set({ erase: "Teilstück", eraserSize: n }), T.tool("Radierer")), { checked: board.eraserSize === n }]), "-", ["Nur aktive Ebene", () => T.set({ eraseLayer: !board.eraseLayer }), { checked: !!board.eraseLayer }], ["Nach Typ entfernen · Seite", Object.keys(T.types).map((n) => [n, () => T.clearType(n)])], ["Nach Typ entfernen · ganzes Heft", Object.keys(T.types).map((n) => [n, async () => (await confirmed("Aus dem ganzen Heft entfernen", `${n} auf allen Seiten von „${S.title(state.book)}“ entfernen?`, "Entfernen", true)) && T.clearType(n, true)])]]);
}
const basic = () => [
  toolBtn("Auswahl", "select"), toolBtn("Lasso", "lasso"), toolBtn("Hand", "hand"), penBtn("Stift"), penBtn("Textmarker"),
  btn(penArt("eraser", "", board.tool === "Radierer"), "Radierer · noch einmal für Arten und Größe", (e) => (board.tool === "Radierer" ? eraserMenu(e.currentTarget) : T.tool("Radierer")), { on: board.tool === "Radierer" }), btn("", "Text", () => T.tool("Text"), { text: "Aa", on: board.tool === "Text", cls: "aa" }),
  btn("shapes", "Formen", (e) => shapeMenu(e.currentTarget), { on: shapes.includes(board.tool) }),
  btn("insert", "Einfügen", (e) => insertMenu(e.currentTarget)),
  toolBtn("Laser", penArt("laser", "", board.tool === "Laser")),
];
const named = (i, label, run, o) => btn(i, label, run, { text: label, cls: "named", ...o });
const rows = {
  Zeichnen: () => [...basic(), line(), swatch(), widthRow(), line(),
    btn("brush", "Pinselstudio", toggleStudio, { on: studioOpen }), line(), toolBtn("Pipette", "pipette"), toolBtn("Fläche füllen", "fill"), toolBtn("Verformen", "warp"), toolBtn("Platz einfügen", "space")],
  Einfügen: () => [toolBtn("Auswahl", "select"), line(), named("image", "Bild", I.choosePicture), named("pdf", "PDF", I.choosePDF), named("table", "Tabelle", () => I.newTable(V.spot())), named("shapes", "Formen", (e) => shapeMenu(e.currentTarget), { on: shapes.includes(board.tool) }), named("", "Text", () => T.tool("Text"), { on: board.tool === "Text" }), named("formula", "Formel", () => editFormula()), named("link", "Link", I.insertLink), named("smile", "Sticker", (e) => I.stickers(e.currentTarget)), named("clip", "Datei", I.chooseFile), named(board.recording ? "stop" : "mic", board.recording ? "Beenden" : "Aufnahme", I.record, { on: !!board.recording, "data-key": "Aufnahme" }), named("frame", "Druckrahmen", () => T.tool("Druckrahmen"), { on: board.tool === "Druckrahmen" }), named("space", "Platz", () => T.tool("Platz einfügen"), { on: board.tool === "Platz einfügen" })],
  Start: () => {
    const s = looks(), hold = { onpointerdown: (e) => e.preventDefault() };
    return [toolBtn("Auswahl", "select"), btn("", "Text", () => T.tool("Text"), { text: "Aa", on: board.tool === "Text", cls: "aa" }), line(),
      drop(s.face ?? "System", () => faces.map((f) => [f, () => format({ face: f }), { checked: f === s.face }]), { ...hold, "data-key": "Schriftart" }), drop(Math.round(s.size ?? 17) + " pt", () => sizes.map((n) => [String(n), () => format({ size: n }), { checked: n === s.size }]), { ...hold, "data-key": "Schriftgröße" }),
      ["bold", "italic", "underline"].map((k, i) => btn(k, ["Fett", "Kursiv", "Unterstreichen"][i], () => format({ [k]: !s[k] }), { on: !!s[k], ...hold })), colorDot("Textfarbe", s.color ?? "000000", (color) => format({ color })), line(),
      btn("copy", "Kopieren", () => clip()), btn("clip", "Einfügen aus Inkadium", () => T.pasteItems(V.spot()) || toast("Die Ablage ist leer. Bilder und Text mit ⌘V einfügen.")), line(),
      named("bolt", "Schnellnotiz", quick), named("star", "Favorit", () => T.edit((p) => ({ ...p, star: !p.star })), { on: !!T.current()?.star }), named("tag", "Tags", P.tags, { on: !!T.current()?.tags?.length })];
  },
  Ansicht: () => {
    const p = T.current(), endless = !!p && !g.paperBox(p);
    return [named("center", "Zentrieren", V.standard), named("full", "Ganze Seite", () => V.fit()), named("paper", "Breite", V.fitWidth), line(),
      named("grid", "Größe", (e) => pop(e.currentTarget, scaleControl(), { cls: "tool" }), { title: "Größe der Leisten", "data-key": "Größe der Leisten" }),
      drop("Raster: " + (p?.grid ?? "–"), () => ["Blanko", "Punkte", "Karos", "Linien"].map((n) => [n, () => (T.set({ grid: n }), T.edit((s) => ({ ...s, grid: n }))), { checked: p?.grid === n }]), { icon: "grid", "data-key": "Raster" }),
      drop("Papier: " + (p?.paper ?? "–"), () => Object.entries(formats).map(([n, label]) => [label, () => setFormat(n), { checked: p?.paper === n }]), { icon: "paper", "data-key": "Papier" }),
      named("full", "Endlos", toggleEndless, { on: endless, title: "Endlospapier an oder aus" }),
      drop("Neue Seiten", newMenu, { icon: "page", title: "Neue Seiten: " + newText(), "data-key": "Neue Seiten" }),
      h("label", { class: "row", "data-key": "Blattfarbe" }, colorDot("Blattfarbe", p?.tint ?? "FFFFFF", (c) => T.edit(({ tint, ...s }) => (c && c !== "FFFFFF" ? { ...s, tint: c } : s)), { none: "Weißes Blatt" }), "Blatt"), drop("Ebenen", layerMenu, { icon: "layers" }), line(),
      named("grid", "Einrasten", () => T.set({ snap: !board.snap }), { on: board.snap }), named("hand", "Finger", () => T.set({ penOnly: !board.penOnly }), { on: !board.penOnly, title: "Mit dem Finger zeichnen", "data-key": "Finger" }), named("eye", "Fokus", focus, { on: board.focus }), named("sun", { "": "Automatisch", light: "Hell", dark: "Dunkel" }[board.theme], () => (T.set({ theme: { "": "light", light: "dark", dark: "" }[board.theme] }), theme()), { "data-key": "Hell oder dunkel" }), named("home", "Seitenkopf", () => T.set({ headings: !board.headings }), { on: board.headings, title: "Neue Seiten mit Titel und Datum", "data-key": "Seitenkopf" }), named("grid", "Übersicht", P.overview), named("print", "Drucken", () => P.print()), named("more", "Leisten", bars, { title: "Leisten anpassen", "data-key": "Leisten anpassen" })];
  },
};
// MARK: Paper

function setFormat(paper) {
  const p = T.current();
  if (!p || p.paper === paper) return;
  const next = convert(p, paper);
  if (!next) return toast("Etwas ist größer als ein Blatt, oder ein Druckrahmen stünde falsch. Die Seite bleibt, wie sie ist.");
  if (T.edit(() => next)) V.standard();
}
export function toggleEndless() {
  const p = T.current();
  if (!p) return;
  setFormat(g.paperBox(p) ? "Endlos" : sheetsFor(p, board.paper));
}
// One size for all bars, applied while the slider moves.
function setScale(value) {
  board.barScale = B.barScale(value);
  T.keepPrefs();
  document.documentElement.style.setProperty("--bars", board.barScale / 100);
  return board.barScale;
}
function scaleControl() {
  const out = h("output", {}), input = h("input", { type: "range", min: 60, max: 140, step: 5, "aria-label": "Größe der Leisten", oninput: () => show(input.value) });
  const show = (v) => {
    input.value = setScale(v);
    out.textContent = board.barScale + " %";
  };
  show(B.barScale(board.barScale));
  return h("div", { class: "scale" }, h("span", {}, "Größe der Leisten"), input, out, say("Zurücksetzen", { title: "Zurücksetzen auf 100 %", onclick: () => show(100) }));
}
const newText = () => (board.paper === "Endlos" || board.sheets === 1 ? board.paper : `${board.paper} · ${board.sheets} Blätter`);
const newMenu = () => ["Neue Seiten", ...Object.entries(formats).map(([n, label]) => [label, () => T.set({ paper: n }), { checked: board.paper === n }]), "-",
  ["Blätter: " + board.sheets, Array.from({ length: 10 }, (_, i) => [String(i + 1), () => T.set({ sheets: i + 1 }), { checked: board.sheets === i + 1 }])]];
export const theme = () => (document.documentElement.dataset.theme = board.theme || (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light"));
export const focus = () => (T.finishEdit(), (board.focus = !board.focus), T.refresh());
const quick = guard(async () => {
  const text = await ask("Schnellnotiz", "", { lines: 5, action: "Als neue Seite" });
  if (!text?.trim()) return;
  newPage(place(), { name: text.trim().split("\n")[0].slice(0, 60), paper: "Endlos" });
  T.add([sized(g.make("Text", [[40, 90], [420, 30]], { value: text.trim(), textWidth: 420, ink: { width: 17 } }))], { choose: false });
});
const layerMenu = () => {
  const p = T.current(), all = T.layers(), pc = (v) => Math.round((v ?? 1) * 100) + " %";
  const about = (n) => {
    const l = T.styleOf(n), off = p.off?.includes(n), i = all.indexOf(n), custom = async () => {
      const v = parseFloat((await ask("Deckkraft in Prozent", String(Math.round((l.opacity ?? 1) * 100))) ?? "").replace(",", "."));
      if (v >= 0) T.restyle(n, { opacity: Math.min(100, v) / 100 });
    };
    return [["Auf dieser Ebene schreiben", () => (off && T.toggleLayer(n), T.set({ layer: n })), { checked: board.layer === n }], [off ? "Einblenden" : "Ausblenden", () => T.toggleLayer(n), { icon: "eye" }],
      ["Auswahl hierher verschieben", () => T.toLayer(n), { disabled: !selection.size || l.locked }], "-",
      ["Deckkraft · " + pc(l.opacity), [...[1, 0.75, 0.5, 0.25].map((v) => [pc(v), () => T.restyle(n, { opacity: v }), { checked: (l.opacity ?? 1) === v }]), ["Andere …", custom]]],
      ["Mischmodus · " + (l.blend ?? "Normal"), T.blendNames.map((v) => [v, () => T.restyle(n, { blend: v }), { checked: (l.blend ?? "Normal") === v }])],
      ["Nur auf der Ebene darunter zeigen", () => T.restyle(n, { clip: !l.clip }), { checked: l.clip }], ["Gesperrt", () => T.restyle(n, { locked: !l.locked }), { checked: l.locked }],
      ["Nach oben", () => T.moveLayer(n, 1), { disabled: p.layers && !i }], ["Nach unten", () => T.moveLayer(n, -1), { disabled: p.layers && i === all.length - 1 }],
      !T.fixedName(n) && ["Umbenennen …", async () => {
        const name = (await ask("Name der Ebene", n))?.trim().slice(0, 60);
        if (name && name !== n) T.renameLayer(n, name);
      }]];
  };
  return [...(p ? all : []).map((n) => [n + (p.off?.includes(n) ? " · ausgeblendet" : "") + (T.styleOf(n).locked ? " · gesperrt" : ""), about(n), { checked: board.layer === n }]), "-", ["Neue Ebene …", async () => {
    const n = await ask("Name der Ebene");
    if (n?.trim()) T.newLayer(n.trim().slice(0, 60));
  }, { icon: "plus" }]];
};
export function toggleStudio() {
  T.finishEdit();
  studioOpen = !studioOpen;
  T.refresh();
}
const barColors = { Textmarker: ["FFCF12", "8DE08A", "F5A3CF", "7EC8E3", "FFA94D"], "": ["000000", "0033A0", "DA291C", "00843D", "8031A7"] };
const penTools = ["Stift", "Marker", "Textmarker"];
function penItems() {
  const using = penTools.includes(board.tool), mine = T.ink(), kind = artOf(using ? board.tool : "Stift", mine);
  return [
    Object.entries(T.pens).map(([n, [tool]]) => {
      const ink = T.penInk(n), art = artOf(tool, ink), on = using && art === kind;
      return btn(penArt(art, on ? mine.color : ink.color, on), n, () => T.usePen(n), { cls: "pen", on });
    }), line(),
    (board.tool === "Stift" ? [1.4, 2.5, 5] : [1.9, 3.3, 6]).map((width, i) => btn("", "Strich " + ["fein", "mittel", "breit"][i], () => T.setInk({ width }), { cls: "stroke s" + i, on: Math.abs(mine.width - width) < 0.05 })), line(),
    (barColors[board.tool] ?? barColors[""]).map((c, i) => h("button", { type: "button", class: "swatch" + (mine.color === c ? " on" : ""), title: "Farbe #" + c, "aria-label": "Farbe #" + c, "data-key": "Farbfeld " + (i + 1), "aria-pressed": String(mine.color === c), style: { background: "#" + c }, onclick: () => T.setInk({ color: c }) })),
    colorDot("Weitere Farbe", mine.color, (color) => T.setInk({ color })),
  ].flat();
}
// Floats above the sheet while a pen is chosen.
function drawPens() {
  const box = $(".penbar");
  box.hidden = !penTools.includes(board.tool) || board.privacy || studioOpen || !W.visible("penbar");
  box.replaceChildren(...B.apply("stifte", penItems()).shown);
}
const toolRow = (tab) => {
  const nodes = rows[tab]().flat(9).filter(Boolean);
  return tab === "Zeichnen" ? W.customize(nodes) : nodes;
};
let toolKey = "";
function drawTools() {
  const box = $(".tools"), s = board.tab === "Start" ? looks() : 0, p = T.current();
  // Rebuilding under the pointer would break sliders and focus.
  const key = JSON.stringify([W.revision(), board.tab, board.bars, board.paper, board.sheets, board.tool, board.inks, board.pen, s, board.erase, board.snap, board.theme, board.focus, board.penOnly, board.headings, !!board.recording, studioOpen, board.privacy, p?.grid, p?.paper, p?.tint, p?.star, p?.tags, board.layer]);
  if (key === toolKey) return;
  toolKey = key;
  drawPens();
  const at = [...box.children].indexOf(document.activeElement), left = box.scrollLeft;
  box.replaceChildren(...B.apply(board.tab, toolRow(board.tab)).shown);
  box.scrollLeft = left;
  if (at >= 0) box.children[at]?.focus({ preventScroll: true });
}

// MARK: Bars over the sheet

let floatKey = "";
function drawFloat() {
  const box = $(".float.top"), ed = board.editor, list = T.selected();
  box.hidden = !(ed || (list.length && !board.privacy));
  if (box.hidden) return void (floatKey = "");
  if (ed) {
    const key = ed.table ? "" : JSON.stringify(["text", ed.now, ed.runs?.()]);
    if (key && key === floatKey) return;
    floatKey = key;
    if (box.contains(document.activeElement) && document.activeElement.matches("input")) return;
    box.replaceChildren(...(ed.table ? ed.bar() : textBar()).filter(Boolean));
    // The bar must not cover what is being written.
    const place = $(".edit,.grid")?.getBoundingClientRect(), low = box.getBoundingClientRect().bottom + 22;
    if (place && ed.shown !== true && place.top < low) V.panBy(0, low - place.top, true);
    ed.shown = true;
    return;
  }
  const key = JSON.stringify([list.map((t) => [t.id, t.hidden, t.index, t.group, t.ink.color, t.angle, t.sx]), I.playing(), board.bars]);
  if (key === floatKey) return;
  floatKey = key;
  const one = list.length === 1 ? list[0] : null, texts = list.filter((t) => g.isText(t) || t.kind === "Tabelle");
  const openWord = one && { Link: "Öffnen", Datei: "Sichern", Audio: I.playing() === one.id ? "Stopp" : "Abspielen", Tabelle: "Bearbeiten", Text: "Bearbeiten" }[one.kind];
  const all = list.every((t) => t.group && t.group === list[0].group);
  const entries = [
    h("b", { "data-key": "Anzahl" }, list.length + " ausgewählt"), openWord && say(openWord, { "data-key": "Öffnen", onclick: () => (one.formula ? editFormula(one) : I.open(one)) }),
    one?.pdfCount > 1 && [btn("left", "Vorige PDF-Seite", () => I.turnPDF(one, -1), { disabled: one.index <= 1 }), h("span", { "data-key": "PDF-Seitenzahl" }, `${one.index} / ${one.pdfCount}`), btn("right", "Nächste PDF-Seite", () => I.turnPDF(one, 1), { disabled: one.index >= one.pdfCount })],
    btn("center", "Auswahl einpassen", I.zoomSelection), texts.length > 0 && "speechSynthesis" in window && btn("speak", "Vorlesen", () => I.readAloud(texts)),
    colorDot("Farbe", list[0].ink.color, (c) => {
      const plain = list.filter((t) => !g.isText(t)), words = list.filter(g.isText);
      if (words.length) format({ color: c });
      if (plain.length) T.changeItems(plain, (t) => ({ ...t, ink: { ...t.ink, color: c } }), words.length > 0);
    }),
    texts.some((t) => !t.formula && t.value.trim()) && btn("cards", "Lernkarten daraus", () => P.study(P.cardText(texts.filter((t) => !t.formula)))),
    btn("rotl", "Nach links drehen", () => T.turn(-Math.PI / 2)), btn("rotr", "Nach rechts drehen", () => T.turn(Math.PI / 2)),
    one?.kind === "Bild" && say("Zuschneiden", { "data-key": "Zuschneiden", onclick: () => I.crop(one) }),
    one && drop("Strecken", () => [["Breite ändern …", () => askStretch(true)], ["Höhe ändern …", () => askStretch(false)], "-", ["Breiter", () => T.stretch(true, 1.1)], ["Schmaler", () => T.stretch(true, 1 / 1.1)], ["Höher", () => T.stretch(false, 1.1)], ["Flacher", () => T.stretch(false, 1 / 1.1)]]),
    drop("Transformieren", () => [["Horizontal spiegeln", () => T.flip(false)], ["Vertikal spiegeln", () => T.flip(true)], ["Originalform", T.straighten], one && g.isMedia(one) && ["Zuschneiden …", () => I.crop(one), { icon: "crop" }], ["Als Sticker sichern …", I.saveSticker, { icon: "smile" }]]),
    btn("copy", "Duplizieren", () => T.duplicate()), btn("lock", "Sperren", T.lockItems), btn(list.every((t) => t.hidden) ? "eye" : "eyeoff", list.every((t) => t.hidden) ? "Nicht mehr privat" : "Privat · fehlt im Präsentationsmodus und PDF", T.hide, { "data-key": "Privat" }),
    drop("Anordnen", () => [["Ganz nach vorn", () => T.order("front")], ["Eine Ebene nach vorn", () => T.order("up")], ["Eine Ebene nach hinten", () => T.order("down")], ["Ganz nach hinten", () => T.order("back")], "-", list.length > 1 && !all && ["Gruppieren", T.group], list.some((t) => t.group) && ["Gruppe lösen", T.ungroup], list.length > 1 && ["Ausrichten", T.arrangements.map((n) => [n, () => T.arrange(n)])], ["Ebene", T.layers().map((n) => [n, () => T.toLayer(n), { disabled: !!T.styleOf(n).locked, checked: list.every((t) => (t.layer ?? "Notizen") === n) }])]]),
    btn("trash", "Löschen", T.removeSelected, { cls: "danger" })].flat().filter(Boolean);
  const { shown, all: every } = B.apply("auswahl", entries), hidden = every.filter((n) => n.classList.contains("off"));
  box.replaceChildren(h("div", { class: "row" }, shown, hidden.length > 0 && btn("more", "Ausgeblendete Einträge", (e) => pop(e.currentTarget, h("div", { class: "row" }, hidden.map((n) => (n.classList.remove("off"), n))), { cls: "tool" }))));
}
async function askStretch(wide) {
  const v = await ask(wide ? "Breite in Prozent" : "Höhe in Prozent", "100", { hint: "100 ist die jetzige Größe. " + (wide ? "Die Höhe" : "Die Breite") + " bleibt gleich. Auch die Griffe an den Seiten strecken und stauchen." });
  const p = parseFloat((v ?? "").replace(",", "."));
  if (p > 0) T.stretch(wide, p / 100);
}
function drawChip() {
  const l = state.book ? S.tree(state.book).treePages() : [], i = l.indexOf(state.page), chip = $(".chip");
  if (!chip) return; // Another tab took over.
  chip.hidden = !T.current();
  const counter = $(".leave .pageCount");
  counter.textContent = (i + 1) + " / " + l.length;
  counter.hidden = !board.privacy;
  $(".leave .lessonTime").hidden = !board.privacy;
  const [, zoom, before, number, after] = chipNodes;
  zoom.textContent = Math.round(V.view.z * 100) + " %";
  before.disabled = i <= 0;
  number.textContent = `${i + 1} / ${l.length}`;
  after.disabled = i >= l.length - 1;
}

// MARK: Timer

let ends = 0, ticking;
const timerMenu = (a) => menu(a, ["Timer", ...[1, 3, 5, 10, 15].map((m) => [m === 1 ? "1 Minute" : m + " Minuten", () => runTimer(m)]), ends > 0 && ["Timer beenden", () => runTimer(0)]]);
function runTimer(m) {
  clearInterval(ticking);
  ends = m ? Date.now() + m * 60000 : 0;
  const box = $(".timer"), tick = () => {
    const left = Math.max(0, Math.ceil((ends - Date.now()) / 1000));
    box.hidden = !ends;
    box.lastChild.textContent = `${String(Math.floor(left / 60)).padStart(2, "0")}:${String(left % 60).padStart(2, "0")}`;
    box.classList.toggle("over", !left);
    if (!left) clearInterval(ticking);
  };
  tick();
  if (m) ticking = setInterval(tick, 250);
}
export const clip = (cut) => {
  const text = T.copy(cut);
  if (text) navigator.clipboard?.writeText(text).catch(() => {});
  else toast("Wähle zuerst etwas aus.");
};

// MARK: Everything together

export function draw() {
  document.body.classList.toggle("focus", board.focus || board.privacy);
  document.body.classList.toggle("class", board.privacy);
  board.editor?.check();
  for (const id of selection) if (!T.current()?.items.some((t) => t.id === id && !style(T.current(), layerOf(t))?.locked)) selection.delete(id);
  if (state.page && !S.page(state.page)) {
    const next = state.book && S.entries.get(state.book)?.body ? state.book : S.library()[0];
    state.page = state.book = null;
    if (next) return openBook(next);
  }
  document.body.classList.toggle("noRail", board.rail === false);
  drawTop();
  drawTools();
  for (const [id, box, nodes] of [["chip", $(".chip"), chipNodes], ["leave", $(".leave"), leaveNodes]]) {
    const { all } = B.apply(id, [...nodes]);
    // Only moved when the order changes, so that the focus stays.
    if (all.some((n, i) => box.children[i] !== n)) box.append(...all);
  }
  drawRail();
  drawSide();
  drawFloat();
  drawChip();
  const box = $(".studio");
  box.hidden = !studioOpen || board.focus || board.privacy;
  if (!box.hidden && !(box.contains(document.activeElement) && document.activeElement.type === "range" && document.activeElement.matches(":active"))) {
    const top = box.scrollTop;
    box.replaceChildren(...studio(toggleStudio).flat(9).filter(Boolean));
    box.scrollTop = top;
  }
  const reason = T.current() && !board.privacy && S.lock(state.page), note = $(".locked"), warning = !board.privacy && state.warning;
  note.hidden = !reason && !warning;
  note.replaceChildren(...[reason, warning, warning && say("Erneut versuchen", { onclick: () => location.reload() })].filter(Boolean).flatMap((x) => [x, " "]));
  $(".empty").hidden = !!T.current();
  $(".leave").hidden = !(board.focus || board.privacy);
  $(".leave .dark").hidden = !board.privacy;
  $(".blackout").hidden = !board.dark;
  V.redraw();
}
// MARK: Bars of one's own

let chipNodes, leaveNodes;
const picks = ["Anzahl", "Öffnen", "Vorige PDF-Seite", "PDF-Seitenzahl", "Nächste PDF-Seite", "Auswahl einpassen", "Vorlesen", "Farbe", "Lernkarten daraus", "Nach links drehen", "Nach rechts drehen", "Zuschneiden", "Strecken", "Transformieren", "Duplizieren", "Sperren", "Privat", "Anordnen", "Löschen"];
function defineBars() {
  const own = (id) => () => ((board.bars ??= {})[id] ??= {});
  const add = (id, title, build, fixed, more) => B.define(id, { title, build, fixed, prefs: own(id), ...more });
  add("Zeichnen", "Werkzeugzeile Zeichnen", () => toolRow("Zeichnen"), ["Auswahl", "Hand", "Stift", "Radierer"], { prefs: W.toolSet, defaults: W.toolDefaults });
  add("Einfügen", "Werkzeugzeile Einfügen", () => toolRow("Einfügen"), ["Auswahl"]);
  add("Start", "Werkzeugzeile Start", () => toolRow("Start"), ["Auswahl"]);
  add("Ansicht", "Werkzeugzeile Ansicht", () => toolRow("Ansicht"), ["Leisten anpassen"]);
  add("reiter", "Reiter oben", tabs, ["Zeichnen", "Ansicht"]);
  add("oben", "Leiste oben rechts", topButtons, ["Zurück", "Weitere Funktionen"]);
  add("stifte", "Stiftleiste über dem Blatt", penItems, []);
  add("auswahl", "Leiste an der Auswahl", () => picks.map((k) => h("button", { "data-key": k })), ["Anzahl", "Löschen"], { contextual: true });
  add("chip", "Ansicht unten rechts", () => [...chipNodes], []);
  add("leave", "Präsentationsleiste", () => [...leaveNodes], ["Beenden"], { contextual: true });
}
export function bars() {
  T.finishEdit();
  const pick = (title, values, value, f) => h("label", {}, title, h("select", { "aria-label": title, onchange: (e) => f(e.target.value) }, Object.entries(values).map(([v, label]) => h("option", { value: v, selected: v === value }, label))));
  const check = (title, on, f) => h("label", {}, h("input", { type: "checkbox", checked: on, onchange: (e) => f(e.target.checked) }), title);
  const look = (redraw) => {
    const { bar, penbar } = W.looks();
    return [
      pick("Farben", { "": "Wie das System", light: "Hell", dark: "Dunkel" }, board.theme, (v) => (T.set({ theme: v }), theme(), redraw())),
      scaleControl(),
      pick("Lage der Werkzeugzeile", { oben: "Oben", unten: "Unten", links: "Links", rechts: "Rechts", schwebend: "Schwebend" }, bar.edge, (edge) => W.changeLook({ edge })),
      check("Werkzeuge beschriften", !!bar.labels, (labels) => W.changeLook({ labels })),
      check("Gruppen trennen", bar.groups !== false, (groups) => W.changeLook({ groups })),
      check("Stiftleiste über dem Blatt", penbar, (penbar) => W.changeLook({ penbar })),
      check("Heftleiste links", board.rail !== false, (rail) => T.set({ rail })),
    ];
  };
  B.openBars({
    look,
    changed: () => (T.set({}), W.keepBars()),
    reset: () => {
      T.set({ theme: "", rail: true });
      theme();
      setScale(100);
      W.changeLook({ edge: "oben", labels: false, groups: true, penbar: true });
    },
  });
}
export function build() {
  board.formula = editFormula;
  $(".menu-side").replaceWith(btn("side", "Spalte ein- oder ausklappen", () => T.set({ side: !board.side })));
  $(".starfilter").replaceWith(btn("star", "Nur Favoriten", () => ((starOnly = !starOnly), T.refresh()), { cls: "starfilter" }));
  $(".find").addEventListener("input", (e) => ((query = e.target.value), T.refresh()));
  $(".bookfind").addEventListener("input", (e) => ((bookQuery = e.target.value), T.refresh()));
  $(".directory header").append(btn("close", "Heftauswahl schließen", () => ((directory = false), T.refresh())));
  $(".directory footer").append(btn("plus", "Neues Heft", newBook, { text: "Neues Heft" }), btn("sync", "Konto und Synchronisation", () => P.account(signOut), { text: "Synchronisation …" }), btn("archive", "Archiv", P.openArchive, { text: "Archiv …" }));
  $(".outline footer").append(btn("cards", "Lernkarten", P.study, { text: "Lernkarten" }), h("div", { class: "split" }, btn("plus", "Neue Seite", () => newPage(), { text: "Neue Seite" }), btn("down", "Papier der neuen Seite", (e) => menu(e.currentTarget, ["Neue Seite", ...Object.entries(formats).map(([n, label]) => [label, () => newPage(place(), { paper: n })]), ["Standard: " + newText(), newMenu()], "-", ["Neuer Abschnitt", () => add("Abschnitt", holder())], ["Neuer Ordner", () => add("Ordner", holder())]]))));
  const zoom = say("100 %", { title: "Auf 100 % · lange drücken für die ganze Seite", "aria-label": "Zoom", onclick: () => (Date.now() - held > 500 && held ? V.fit() : V.zoomTo(1)), onpointerdown: () => (held = Date.now()) });
  let held = 0;
  zoom.dataset.key = "Zoom";
  chipNodes = [btn("center", "Ansicht zentrieren", V.standard, { cls: "center" }), zoom, btn("left", "Vorige Seite", () => neighbor(-1)), h("span", { "data-key": "Seitenzahl" }), btn("right", "Nächste Seite", () => neighbor(1))];
  $(".chip").append(...chipNodes);
  $(".saved").addEventListener("click", () => P.account(signOut));
  $(".path").addEventListener("click", () => T.current() && S.mayWrite() && (T.set({ side: true }), (renaming = state.page), (directory = false), T.refresh()));
  $(".veil").addEventListener("click", () => T.set({ side: false }));
  $(".empty").append(say("Neue Seite", { class: "main", onclick: () => newPage() }));
  $(".timer").append(btn("close", "Timer beenden", () => runTimer(0)), h("b", {}));
  $(".leave").append(
    btn("left", "Vorige Seite", () => neighbor(-1)),
    say("", { class: "pageCount", title: "Seitenübersicht", "data-key": "Seitenzahl", onclick: P.overview }),
    btn("right", "Nächste Seite", () => neighbor(1)),
    btn("timer", "Timer", (e) => timerMenu(e.currentTarget), { cls: "lessonTime" }), btn("laser", "Laser", () => ((board.tool = board.tool === "Laser" ? "Hand" : "Laser"), T.refresh())), btn("sun", "Abdunkeln oder einblenden", () => ((board.dark = !board.dark), T.refresh()), { cls: "dark" }), say("Beenden", { "data-key": "Beenden", onclick: () => (board.privacy ? privacy(false) : focus()) }));
  leaveNodes = [...$(".leave").children];
  defineBars();
  resizable($(".side"), "Spalte", { grip: $(".side-edge") });
  resizable($(".studio"), "Pinselstudio", { grip: $(".studio-edge"), x: -1 });
  $(".blackout").addEventListener("click", () => ((board.dark = false), T.refresh()));
  V.hooks.moved = () => {
    drawChip();
    board.editor?.locate();
  };
  theme();
  matchMedia("(prefers-color-scheme: dark)").addEventListener("change", theme);
  $(".tree").addEventListener("scroll", paintThumbs, { passive: true });
}
