import { resizable } from "./resize.js";
const one = (q) => document.querySelector(q);
const context = () => {
  if (one("#feedback")) return "Korrektur";
  if (document.body.classList.contains("class")) return "Präsentieren";
  if (location.pathname === "/verwaltung") return "Verwaltung";
  if (one("#view") || location.pathname === "/code") return "Kurse";
  if (one(".stage")) return "Zeichnen";
  return "Start";
};
const guide = document.createElement("dialog");
guide.id = "inkGuide";
guide.setAttribute("aria-labelledby", "guideTitle");
guide.innerHTML = `<div class="guideHead"><h2 id="guideTitle">Inkadium-Hilfe</h2><button type="button">Schließen</button></div>
  <input type="search" aria-label="In allen Themen suchen" placeholder="In allen Themen suchen" autofocus>
  <select aria-label="Themenbereich"></select><div class="guideResults" tabindex="0"></div>`;
const search = guide.querySelector("input"), groups = guide.querySelector("select"), results = guide.querySelector(".guideResults");
guide.querySelector("button").onclick = () => guide.close();
resizable(guide, "Hilfe", { both: true, center: true });
const fold = (s) => s.toLocaleLowerCase("de").normalize("NFD").replace(/\p{M}/gu, "").replaceAll("ß","ss");
let topics;
function render() {
  const words = fold(search.value.trim()).split(/\s+/).filter(Boolean);
  const found = topics.filter(({group,title,body}) => words.length
    ? words.every((w) => fold(group + " " + title + " " + body).includes(w))
    : groups.value === "Alle" || group === groups.value);
  results.replaceChildren();
  if (!found.length) results.textContent = "Kein Treffer. Versuche einen kürzeren Begriff.";
  for (const { title, body, group } of found) {
    const item = document.createElement("section");
    for (const [tag, value] of [["small",group],["h3",title],["p",body]]) {
      const node = document.createElement(tag);
      node.textContent = value;
      item.append(node);
    }
    results.append(item);
  }
  results.scrollTop = 0;
}
async function openGuide() {
  if (guide.open) return;
  document.body.append(guide);
  guide.showModal();
  search.value = "";
  search.focus();
  if (!topics) {
    results.textContent = "Lade Hilfe …";
    try {
      topics = await fetch("/app/guide.json").then((response) => response.json());
      groups.replaceChildren(...["Alle", ...new Set(topics.map((t) => t.group))].map((name) => new Option(name, name)));
    } catch {
      topics = null;
      results.textContent = "Hilfe konnte nicht geladen werden. Prüfe die Verbindung und öffne die Hilfe erneut.";
      return;
    }
  }
  groups.value = context();
  render();
}
search.oninput = () => { if (topics) { groups.value = "Alle"; render(); } };
groups.onchange = () => { search.value = ""; render(); };
guide.onclose = () => guide.remove();
guide.onkeydown = (e) => e.stopPropagation();
function button() {
  const b = document.createElement("button");
  b.className = "inkHelp";
  b.type = "button";
  b.title = "Hilfe (F1)";
  b.setAttribute("aria-label", "Inkadium-Hilfe");
  b.textContent = "?";
  b.onclick = openGuide;
  return b;
}
const launch = button();
document.body.append(launch);
new MutationObserver((changes) => {
  for (const change of changes) for (const node of change.addedNodes) {
    if (node instanceof HTMLDialogElement && node !== guide && !node.querySelector(".inkHelp")) node.append(button());
  }
  if (!launch.isConnected) document.body.append(launch);
}).observe(document.body, { childList: true });
addEventListener("keydown", (e) => {
  if (e.key === "F1" || ((e.ctrlKey || e.metaKey) && e.key === "?")) {
    e.preventDefault();
    e.stopImmediatePropagation();
    openGuide();
  }
}, true);
