import { notebook } from "./covers.js";
import { $, h, say, sheet, guard, fail, toast } from "./dom.js";
import { resizable } from "./resize.js";
import * as S from "./store.js";
import * as T from "./tools.js";
import * as P from "./panels.js";
import * as I from "./insert.js";
import * as U from "./ui.js";
import * as B from "./bars.js";

const interests = ["Notizen & Organisation", "Studieren & Lernen", "Unterrichten", "Zeichnen & Gestalten", "Arbeiten & Planen", "Selbst zusammenstellen"];
const standard = ["Auswahl", "Lasso", "Hand", "Stift", "Textmarker", "Radierer", "Text", "Formen", "Einfügen", "Laser"];
const newSet = () => ({ order: [...standard], edge: "oben", colors: [], groups: true });
let prefs, generation = 0;
const active = () => prefs.sets.find(x => x.name === prefs.active);
export const revision = () => generation;
export const visible = name => prefs?.[name] !== false;
const save = () => S.setOwn("workspace-v1", prefs).catch(fail);
export async function init() {
  prefs = await S.own("workspace-v1", { active: "Standard", sets: [{ name: "Standard", ...newSet() }],
    recent: [], choices: [], keys: ["Stift", "Radierer", "Text"], accent: "Standard" });
  // The three switches of before 1.11, taken over once.
  if (T.board.hiddenTools.length) {
    for (const set of prefs.sets) set.hidden ??= [...T.board.hiddenTools];
    S.setOwn("workspace-v1", prefs).then(() => T.set({ hiddenTools: [] })).catch(fail);
  }
  // Small, medium and large of before became a percentage.
  if (T.board.barScale == null) T.set({ barScale: B.barScale(undefined, active()?.size) });
  apply();
}
export function visit(id) {
  if (!prefs || prefs.recent[0] === id) return;
  prefs.recent = [id, ...prefs.recent.filter(x => x !== id)].slice(0, 12);
  save();
}
export function launch(want) {
  if (want || $("dialog") || T.board.privacy) return;
  if (!prefs.seen && !S.library().length) setup();
  else if (prefs.home) home();
}
const colors = { Standard: "", Blau: "#2263ba", Violett: "#7945ac", Grün: "#13704d", Rostrot: "#b1462d" };
function apply() {
  const bar = active();
  document.body.dataset.edge = bar.edge;
  document.documentElement.style.setProperty("--bars", B.barScale(T.board.barScale) / 100);
  document.body.classList.toggle("noCards", !visible("cards"));
  for (const key of ["--teal", "--ink-accent", "--band"]) document.documentElement.style.setProperty(key, colors[prefs.accent]);
  generation++;
}
function changed() { apply(); save(); T.refresh(); }
const check = (title, on, f) => h("label", { class: "row" }, h("input", { type: "checkbox", checked: on, onchange: e => f(e.target.checked) }), title);
const select = (title, values, value, f) => h("label", { class: "row" }, title,
  h("select", { onchange: e => f(e.target.value) }, values.map(v => h("option", { selected: v === value }, v))));
const panel = (name, ...content) => sheet(name, content, { cls: "workspace" });
const action = (label, run, disabled) => say(label, { disabled, onclick: guard(() => {
  $("dialog.workspace")?.close();
  return run();
}) });
function setup() {
  const choice = new Set(prefs.choices);
  prefs.seen = true;
  save();
  panel("Was möchtest du mit Inkadium machen?",
    h("p", {}, "Mehrfachauswahl möglich. Alle Funktionen bleiben über die Befehlssuche erreichbar."),
    interests.map((label, i) => check(label, choice.has(i), on => on ? choice.add(i) : choice.delete(i))),
    h("div", { class: "row" }, action("Später", () => {}), action("Weiter", () => {
      prefs.choices = [...choice];
      if (choice.size && !choice.has(5)) {
        const first = [["Stift","Text"],["Textmarker","Text"],["Stift","Laser"],["Stift","Radierer","Lasso"],["Text","Auswahl"]];
        prefs.cards = prefs.courses = choice.has(1) || choice.has(2);
        prefs.active = "Empfehlung";
        prefs.sets = prefs.sets.filter(x => x.name !== prefs.active);
        prefs.sets.push({ ...newSet(), name: prefs.active, order: [...new Set([...prefs.choices.flatMap(i => first[i]), ...standard])] });
      }
      changed();
      if (choice.has(5)) settings(); else home();
    })));
}
// The tool row of "Zeichnen" belongs to the chosen set, every other bar to the device alone.
const fresh = () => ({ order: [...standard], hidden: [] });
export const toolSet = () => active() ?? {};
export const toolDefaults = fresh;
export const looks = () => ({ bar: active(), penbar: visible("penbar") });
export function changeLook({ penbar, ...values }) {
  if (penbar !== undefined) prefs.penbar = penbar;
  Object.assign(active(), values);
  changed();
}
export const keepBars = () => changed();
export function customize(nodes) {
  if (!prefs) return nodes;
  const bar = active();
  if (bar.labels) for (const t of nodes) if (standard.includes(B.keyOf(t))) {
    if (!t.querySelector("span")) t.append(h("span", {}, B.keyOf(t)));
    t.classList.add("named");
  }
  const own = [];
  if (bar.pen) own.push(say("Lieblingsstift", { onclick: () => { T.tool("Stift"); T.setInk(bar.pen); } }));
  for (const c of bar.colors) own.push(say("", { title: "#" + c, style: { background: "#" + c }, onclick: () => T.setInk({ color: c }) }));
  // Own favourites stand behind the tools.
  const at = nodes.reduce((last, n, i) => (standard.includes(B.keyOf(n)) ? i + 1 : last), 0);
  return [...nodes.slice(0, at), ...own, ...nodes.slice(at).filter((x) => bar.groups !== false || x.tagName !== "HR")];
}
function settings() {
  const bar = active(), input = h("input", { placeholder: "Name der neuen Leiste", maxLength: 40 });
  const update = key => value => { bar[key] = value; changed(); };
  panel("Anpassen",
    h("div", { class: "row" }, action("Leisten anpassen …", U.bars)),
    select("Werkzeugleiste", prefs.sets.map(x => x.name), prefs.active, name => {
      prefs.active = name; changed(); $("dialog.workspace").close(); settings();
    }),
    h("div", { class: "row" }, input, say("Kopie anlegen", { onclick: () => {
      const name = input.value.trim();
      if (!name || name === "Empfehlung" || prefs.sets.some(x => x.name === name)) return input.focus();
      prefs.sets.push({ ...structuredClone(bar), name }); prefs.active = name;
      changed(); $("dialog.workspace").close(); settings();
    } })),
    h("div", { class: "row" },
      say("Stift merken", { onclick: () => update("pen")({ ...T.board.inks.Stift }) }),
      say("Farbe merken", { onclick: () => update("colors")([...new Set([...bar.colors,T.ink().color])]) }),
      say("Favoriten leeren", { onclick: () => { bar.pen = null; update("colors")([]); } })),
    select("Akzent", Object.keys(colors), prefs.accent, x => { prefs.accent = x; changed(); }),
    ["courses","cards"].map((key,i) => check(["Kurse","Lernkarten"][i], visible(key), x => { prefs[key] = x; changed(); })),
    prefs.keys.map((v,i) => select("⌥⌘ / Strg+Alt + " + (i+1), standard.filter(x => !["Formen","Einfügen"].includes(x)), v, x => { prefs.keys[i] = x; changed(); })),
    action("Zur Startseite", home));
}
export const shortcut = i => prefs?.keys[i];
function beside(id) {
  const p = S.page(id);
  if (!p || T.board.privacy) return;
  $(".reference")?.remove();
  const handle = h("button", { class: "edge" });
  const ref = h("aside", { class: "reference" }, handle, h("div", { class: "refbody" },
    h("b", {}, p.name + " · Lesekopie"),
    say("Tauschen", { onclick: () => {
      if (!S.page(id)) return ref.remove();
      beside(S.state.page); T.go(id);
    } }), say("Schließen", { onclick: () => ref.remove() }), P.thumb(p, 550, 4)));
  $("main").append(ref);
  resizable(ref, "Referenz", { grip: handle, x: -1 });
}
function cards(ids) {
  return h("div", { class: "gallery" }, ids.filter(id => S.page(id)).map(id => {
    const page = S.page(id), open = action(page.name, () => T.go(id));
    open.prepend(P.thumb(page, 128));
    return h("div", {}, open, action("Daneben anzeigen", () => beside(id)));
  }));
}
async function gallery() {
  const templates = await S.own("templates", []);
  const grid = prefs.choices.includes(3) ? "Blanko" : prefs.choices.includes(4) ? "Linien" : "Punkte";
  const papers = [...new Set([grid,"Punkte","Karos","Linien","Blanko"])].map(name =>
    T.sheetFor(T.current().node.toLowerCase(), { name, paper: "A4 Hoch", sheets: 1, grid: name }));
  panel("Vorlagen", h("div", { class: "gallery" }, [...templates,...papers].map(page => {
    const button = action(page.name, () => { if (!T.locked()) T.go(S.addPage(P.copyOf(page), S.state.page)); }, !!T.locked());
    button.prepend(P.thumb(page,128));
    return button;
  })));
}
function historyPanel() {
  const steps = S.past.slice(-20).reverse();
  panel("Verlauf", "Rückgängig betrifft alle Änderungen des Schritts.",
    h("div", { class: "row" }, action("Rückgängig", () => T.undo(), !steps.length), action("Wiederholen", () => T.undo(true), !S.future.length)),
    h("div", { class: "gallery" }, steps.map((step,i) => {
      const page = step.find(x => x.before?.page)?.before.page;
      return h("div", {}, page && P.thumb(page,128), "−" + (i+1) + " · " + (page?.name ?? "Struktur"));
    })));
}
function actions() {
  return [["Schnellnotiz", () => U.newPage(undefined, { paper: "Endlos" })], ["PDF öffnen", I.choosePDF, !T.current()],
    ["Vorlagen", gallery, !T.current()], ["Verlauf", historyPanel], ["Anpassen", settings], ["Einrichtung", setup],
    ["Archiv", P.openArchive], ["Kurse", () => location.assign("/")], ["Lernkarten", P.study, !S.state.book],
    ["Pinselstudio", U.toggleStudio], ["Präsentationsmodus", () => U.privacy(true), !T.current()], ["Link einfügen", I.insertLink, !T.current()], ["Leisten anpassen", U.bars], ["Endlospapier an oder aus", U.toggleEndless, !T.current()]];
}
export function home() {
  T.finishEdit();
  const recent = prefs.recent.filter(id => S.page(id));
  const stars = S.library().flatMap(b => S.tree(b).treePages().filter(id => S.page(id)?.star));
  const grid = h("div", { class: "shelf" });
  const search = h("input", { type: "search", placeholder: "Notizbücher suchen", "aria-label": "Notizbücher suchen" });
  const render = () => {
    const query = search.value.trim().toLowerCase();
    const books = S.library().filter(id => S.title(id).toLowerCase().includes(query))
      .sort((a,b) => S.title(a).localeCompare(S.title(b),"de"));
    const add = action("+ Neues Notizbuch", U.newBook);
    add.className = "newCover";
    grid.replaceChildren(...(query ? [] : [add]), ...books.map(id => notebook(id,prefs, () => {
      dialog.close(); U.openBook(id);
    }, () => { save(); render(); })));
    if (!grid.childElementCount) grid.append("Keine passenden Notizbücher");
  };
  const all = actions();
  const dialog = sheet("Meine Notizbücher", [
    h("div", { class: "shelfBar" }, ...[0,1,2,4].map(i => action(...all[i])), search),
    grid,
    recent.length > 0 && [h("h3", {}, "Zuletzt geöffnet"), cards(recent)],
    stars.length > 0 && [h("h3", {}, "Favoriten"), cards(stars.slice(0,12)), stars.length > 12 && action("Alle suchen", P.openSearch)],
    h("div", { class: "shelfBar" }, ...[3,5,6,7,8,9].filter(i =>
      i === 7 ? visible("courses") : i === 8 ? visible("cards") : i !== 9 || prefs.choices.includes(3)).map(i => action(...all[i]))),
    check("Beim Start diese Übersicht zeigen", prefs.home, x => { prefs.home = x; save(); })
  ], { cls: "workspace libraryHome" });
  search.oninput = render;
  render();
}
export function commands() {
  const items = [["Startseite",home], ["Seitensuche",P.openSearch], ...actions(),
    ...standard.filter(x => !["Formen","Einfügen"].includes(x)).map(name => [name, () => T.tool(name)]),
    ...B.hiddenEntries($(".topright [title='Weitere Funktionen']"))];
  const list = h("div", { class: "actions" }), input = h("input", { type: "search", placeholder: "Befehl oder Seite suchen", autofocus: true });
  input.oninput = () => {
    const query = input.value.trim().toLowerCase();
    const matches = items.filter(([name]) => name.toLowerCase().includes(query));
    if (query) for (const {id,name} of P.search(query).slice(0,12)) matches.push([name, () => T.go(id)]);
    list.replaceChildren(...matches.map(a => action(...a)));
  };
  input.onkeydown = e => { if (e.key === "Enter") list.querySelector("button:enabled")?.click(); };
  input.oninput();
  panel("Befehlssuche", input, list);
  input.focus();
}
