// Which entries the bars show and in which order. Kept on this device.
import { btn, h, pop, say, sheet } from "./dom.js";

// Size of all bars in percent. Who had chosen small or large before 1.11 keeps about that.
export const barScale = (value, before) => {
  const v = Number(value ?? { Klein: 75, Groß: 120 }[before] ?? 100);
  return Number.isFinite(v) ? Math.min(140, Math.max(60, Math.round(v / 5) * 5)) : 100;
};
// What an entry is called, also while its label shows a value.
export const keyOf = (n) => (n.dataset.key ||= (n.title || n.getAttribute("aria-label") || n.textContent).split(" · ")[0].trim());

// The saved order. Entries it does not know yet stay behind the one they follow by nature.
export function merge(saved = [], keys) {
  const out = saved.filter((k) => keys.includes(k));
  keys.forEach((k, i) => {
    if (!out.includes(k)) out.splice(out.indexOf(keys[i - 1]) + 1, 0, k);
  });
  return out;
}
// A new order that keeps the place of entries which are gone at the moment, like favourites.
export const reorder = (old = [], next) => merge(next, [...old, ...next.filter((k) => !old.includes(k))]);
// The order to show, and what of it is left out. What cannot be done without always stays.
export function arrangement(keys, { order, hidden } = {}, fixed = []) {
  return { order: merge(order, keys), hidden: keys.filter((k) => hidden?.includes(k) && !fixed.includes(k)) };
}

const bars = new Map(); // id -> {title, build, fixed, prefs, defaults}
export const define = (id, bar) => bars.set(id, { fixed: [], ...bar });

// The nodes of a bar as wanted: `shown` in order with the lines kept between groups, `all` with the
// hidden ones marked, for bars whose nodes stay in the page.
export function apply(id, nodes) {
  const bar = bars.get(id), items = nodes.filter((n) => n.tagName !== "HR");
  const { order, hidden } = arrangement(items.map(keyOf), bar.prefs(), bar.fixed);
  const sorted = [...items].sort((a, b) => order.indexOf(keyOf(a)) - order.indexOf(keyOf(b)));
  let i = 0;
  const all = nodes.map((n) => (n.tagName === "HR" ? n : sorted[i++]));
  // A tool in use stays in sight.
  const off = (n) => hidden.includes(n.dataset.key) && !n.classList.contains("on");
  for (const n of items) n.classList.toggle("off", off(n));
  const shown = all.filter((n) => n.tagName === "HR" || !off(n)).filter((n, i, l) => n.tagName !== "HR" || (i && l[i - 1].tagName !== "HR" && l.slice(i + 1).some((x) => x.tagName !== "HR")));
  return { shown, all };
}

// Runs a hidden entry. Its menu opens at `anchor`, what is no button is shown in a box of its own.
export function use(node, anchor) {
  if (node.tagName !== "BUTTON") return pop(anchor, node, { cls: "tool" });
  if (node.isConnected) return node.click();
  const r = anchor.getBoundingClientRect(), at = h("div", { class: "ghost", style: { left: r.left + "px", top: r.top + "px", width: r.width + "px", height: r.height + "px" } }, node);
  document.body.append(at);
  node.click();
  at.remove();
}
// All hidden entries as [name, run] for menus and the command search.
export function hiddenEntries(anchor) {
  return [...bars].filter(([, b]) => !b.contextual).flatMap(([, bar]) => {
    const hidden = bar.prefs().hidden;
    if (!hidden?.length) return [];
    return bar.build().filter((n) => n.tagName !== "HR" && hidden.includes(keyOf(n)) && !bar.fixed.includes(keyOf(n)))
      .map((n) => [`${keyOf(n)} · ${bar.title}`, () => use(n, anchor)]);
  });
}

// MARK: The window

let chosen = "Zeichnen";
export function openBars({ look, changed, reset }) {
  const body = h("div", { class: "bars" });
  const draw = (focus) => {
    const bar = bars.get(chosen), prefs = bar.prefs();
    const keys = [...new Set(bar.build().filter((n) => n.tagName !== "HR").map(keyOf))];
    const { order, hidden } = arrangement(keys, prefs, bar.fixed);
    const save = (values) => {
      Object.assign(prefs, values);
      changed();
      draw();
    };
    const move = (from, to, button) => {
      if (from < 0 || to < 0 || to >= order.length) return;
      const next = [...order];
      next.splice(to, 0, ...next.splice(from, 1));
      Object.assign(prefs, { order: reorder(prefs.order, next) });
      changed();
      draw(button === undefined ? null : [order[from], button]);
    };
    const rows = order.map((name, i) => {
      const fixed = bar.fixed.includes(name);
      return h("li", { draggable: true, "data-name": name,
        ondragstart: (e) => e.dataTransfer.setData("text/ink-bar", name),
        ondragover: (e) => e.preventDefault(),
        ondrop: (e) => (e.preventDefault(), move(order.indexOf(e.dataTransfer.getData("text/ink-bar")), i)) },
        h("span", { "aria-hidden": "true" }, "⠿"),
        h("label", {}, h("input", { type: "checkbox", checked: !hidden.includes(name), disabled: fixed, onchange: (e) => save({ hidden: e.target.checked ? hidden.filter((k) => k !== name) : [...hidden, name] }) }), name, fixed && h("small", {}, " · immer sichtbar")),
        say("↑", { title: name + " nach vorn", "aria-label": name + " nach vorn", disabled: !i, onclick: () => move(i, i - 1, 0) }),
        say("↓", { title: name + " nach hinten", "aria-label": name + " nach hinten", disabled: i === order.length - 1, onclick: () => move(i, i + 1, 1) }));
    });
    rows.forEach((row) => row.querySelectorAll("button").forEach((b, k) => (b.dataset.way = k)));
    body.replaceChildren(
      h("h3", {}, "Darstellung"), h("div", { class: "look" }, look(() => draw())),
      h("h3", {}, "Einträge"),
      h("label", { class: "row" }, "Leiste", h("select", { "aria-label": "Leiste", onchange: (e) => ((chosen = e.target.value), draw()) }, [...bars].map(([id, b]) => h("option", { value: id, selected: id === chosen }, b.title)))),
      h("p", { class: "dim" }, "Haken: sichtbar. Reihenfolge durch Ziehen oder mit den Pfeilen. Ausgeblendetes bleibt unter „Mehr“ und in der Befehlssuche."),
      h("ul", {}, rows),
      h("footer", {}, say("Diese Leiste zurücksetzen", { onclick: () => save(bar.defaults?.() ?? { order: [], hidden: [] }) }),
        say("Alles zurücksetzen", { onclick: () => {
          for (const b of bars.values()) Object.assign(b.prefs(), b.defaults?.() ?? { order: [], hidden: [] });
          reset();
          changed();
          draw();
        } })));
    // Keyboard users stay on the entry they are moving.
    if (focus) {
      const row = [...body.querySelectorAll("li")].find((r) => r.dataset.name === focus[0]);
      (row?.querySelector(`button[data-way="${focus[1]}"]:enabled`) ?? row?.querySelector("button:enabled"))?.focus();
    }
  };
  draw();
  return sheet("Leisten anpassen", body, { cls: "barsWindow" });
}
