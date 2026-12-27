import { h, say, sheet } from "./dom.js";
import { title } from "./store.js";

const palette = ["#1d5860","#386ea1","#232f53","#6c538e","#aa5364","#c36a47","#c9943b","#63826b","#324344","#151719"];
const patterns = ["Uni","Punkte","Karos","Diagonal","Wellen","Bögen"];
const fonts = { Klassisch: "Georgia, serif", Modern: "system-ui", Rund: "ui-rounded, system-ui", Schreibmaschine: "monospace", Handschrift: "Noteworthy, cursive" };
function cover(id, style) {
  return h("div", { class: "cover", "data-pattern": style.pattern, style: { backgroundColor: style.color } },
    h("strong", { class: style.label ? "label" : "", style: { fontSize: style.size + "px", fontFamily: fonts[style.font] } }, title(id)),
    style.band && h("i"));
}
export function notebook(id, prefs, open, done) {
  const seed = parseInt(id.slice(0,4),16);
  const draft = { color: palette[seed % palette.length], pattern: patterns[seed % patterns.length],
    size: 19, font: "Klassisch", band: true, label: true, ...prefs.covers?.[id] };
  const edit = () => {
    const preview = h("div", { class: "previewCover" }, cover(id,draft));
    const set = key => value => {
      draft[key] = value;
      preview.replaceChildren(cover(id,draft));
    };
    const select = (name,key,options) => h("label", {}, name, h("select", { onchange: e => set(key)(e.target.value) },
      options.map(x => h("option", { selected: draft[key] === x }, x))));
    const check = (name,key) => h("label", {}, name, h("input", { type: "checkbox", checked: draft[key], onchange: e => set(key)(e.target.checked) }));
    const color = h("input", { type: "color", value: draft.color, "aria-label": "Eigene Farbe", oninput: e => set("color")(e.target.value) });
    const dialog = sheet("Einband gestalten", h("div", { class: "coverEditor" }, preview,
      h("div", { class: "coverFields" },
        h("div", { class: "colorChoices" }, palette.map(hex => say("", { title: hex, style: { background: hex }, onclick: () => {
          color.value = hex; set("color")(hex);
        } })), color),
        select("Muster","pattern",patterns), select("Schrift","font",Object.keys(fonts)),
        h("label", {}, "Schriftgröße", h("input", { type: "range", min: 13, max: 30, value: draft.size, oninput: e => set("size")(Number(e.target.value)) })),
        check("Titeletikett","label"), check("Gummiband","band"),
        h("small", {}, "Einbände werden in diesem Browser gespeichert."),
        h("footer", {}, say("Abbrechen", { onclick: () => dialog.close() }), say("Einband speichern", { class: "main", onclick: () => {
          prefs.covers ??= {};
          prefs.covers[id] = draft;
          dialog.close();
        } })))), { cls: "workspace", onclose: done });
  };
  return h("article", {},
    h("button", { class: "openCover", "aria-label": title(id), onclick: open, oncontextmenu: e => { e.preventDefault(); edit(); } }, cover(id,draft)),
    h("div", { class: "caption" }, h("b", { title: title(id) }, title(id)),
      say("Gestalten", { title: "Einband gestalten", onclick: edit })));
}
