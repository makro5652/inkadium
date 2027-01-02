import { majorityLandscape } from "./app/format.js";
import { courseDrawing } from "./app/course-drawing.js";
import { recipients, hasFeedback, clearFeedback, feedbackDraft, sendDrafts, unsent, points, number } from "./app/course-tools.js";
import { scoresHTML, gridHTML, scoreGrid, editRubric, previewShow, withAnswer, endShow } from "./app/grading.js";
const $ = (s) => document.querySelector(s),
  main = $("main"),
  nav = $("nav");
const esc = (x) =>
  String(x ?? "").replace(
    /[&<>"']/g,
    (c) =>
      ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[
        c
      ],
  );
const roles = {
    admin: "Administration",
    teacher: "Lehrkraft",
    student: "Schüler/in",
  },
  states = {
    open: "In Arbeit",
    submitted: "Abgegeben",
    returned: "Zur Überarbeitung",
    reviewed: "Zurückgegeben",
  };
const paths = {
  user: "M20 21v-2a5 5 0 0 0-5-5H9a5 5 0 0 0-5 5v2 M16 7a4 4 0 1 1-8 0 4 4 0 1 1 8 0",
  key: "M5 10h14v11H5z M8 10V7a4 4 0 0 1 8 0v3M12 15v2",
  eye: "M2 12Q12-3 22 12Q12 27 2 12M15 12a3 3 0 1 1-6 0 3 3 0 1 1 6 0",
  hide: "M3 3l18 18M2 12q2-4 5-5m4-2q7-1 11 7l-3 4M5 15q5 6 11 3",
  next: "M4 12h16m-7-7 7 7-7 7",
  home: "M4 4h16v16H4zM9 4v16m4-11h3",
  users:
    "M3 20v-1a5 5 0 0 1 5-5h3a5 5 0 0 1 5 5v1M13 7a3.5 3.5 0 1 1-7 0 3.5 3.5 0 1 1 7 0M17 4q6 3 0 7m1 4q4 1 3 5",
  logout: "M11 4H4v16h7M10 12h11m-5-5 5 5-5 5",
  password: "M5 10h14v11H5z M8 10V7a4 4 0 0 1 8 0v3",
  search: "M17 10a7 7 0 1 1-14 0 7 7 0 1 1 14 0m-2 5 6 6",
  course: "M6 3h13v18H6a2 2 0 0 1 0-4h13M4 19V5a2 2 0 0 1 2-2m3 5h6",
  section: "M8 3 5 21M18 3l-3 18M3 9h18M2 15h18",
  pen: "M4 16 16 4q2-2 4 0t0 4L8 20l-5 1zM14 6l4 4",
  text: "M4 8V4h16v4M12 4v16M8 20h8",
  erase: "M10 20 3 13 14 2l7 7-11 11h11M7 9l7 7",
  undo: "M9 4 3 10l6 6M3 10h10q8 0 8 10",
  print: "M6 9V3h12v6m-12 9H3V9h18v9h-3M6 14h12v7H6z",
  save: "M4 3h13l4 4v14H3V3zM8 3v6h8V3M8 21v-7h8v7",
  refresh: "M20 10a8 8 0 1 0 0 5M20 4v6h-6",
  sun: "M17 12a5 5 0 1 1-10 0 5 5 0 1 1 10 0M12 1v2m0 18v2M1 12h2m18 0h2M4 4l2 2m12 12 2 2M4 20l2-2M18 6l2-2",
  moon: "M21 14A9 9 0 0 1 10 3a9 9 0 1 0 11 11",
};
const icons = {
  home: "home",
  users: "users",
  user: "users",
  key: "key",
  password: "key",
  section: "section",
  course: "course",
  pen: "pen",
  text: "text",
  erase: "erase",
  undo: "undo",
  print: "print",
  save: "save",
  backup: "save",
  submit: "export",
  distribute: "export",
  material: "course",
  job: "course",
};
Object.assign(paths, {
  job: paths.course,
  material: paths.course,
  submit: paths.next,
  distribute: paths.next,
  backup: paths.save,
});
const line = (n) =>
  paths[n]
    ? `<svg class="outline" aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="${paths[n]}"/></svg>`
    : "";
const ico = (n) =>
  icons[n]
    ? `<img class="glyph" src="/aqua/${icons[n]}.svg" alt="">${line(n)}`
    : paths[n]
      ? `<svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="${paths[n]}"/></svg>`
      : "";
const art =
  '<img class="art" src="/aqua/notebook.svg" alt=""><img class="art modernMark" src="/aqua/modern.svg" alt="">';
const design = $("#design");
function applyDesign(value) {
  const kind = ["classic", "revu"].includes(value) ? value : "modern";
  document.documentElement.dataset.design = kind;
  design.value = kind;
  const file = kind === "classic" ? "/aqua/notebook.svg" : "/aqua/modern.svg";
  $(".logo").src = file;
  $("link[rel=icon]").href = file;
}
try {
  applyDesign(localStorage.getItem("nwDesign"));
} catch {
  applyDesign("modern");
}
design.onchange = () => {
  applyDesign(design.value);
  appearance(mode);
  try {
    localStorage.setItem("nwDesign", design.value);
  } catch {}
};
const theme = $("#theme");
function appearance(mode) {
  const revu = design.value === "revu";
  theme.hidden = revu;
  document.documentElement.dataset.theme = revu ? "dark" : mode;
  theme.innerHTML = ico(mode === "dark" ? "sun" : "moon") + (mode === "dark" ? "Hell" : "Dunkel");
  theme.title = mode === "dark" ? "Helle Ansicht" : "Dunkle Ansicht";
}
let mode = "light";
try {
  mode = localStorage.getItem("nwTheme") || mode;
} catch {}
appearance(mode);
theme.onclick = () => {
  mode = mode === "dark" ? "light" : "dark";
  appearance(mode);
  try {
    localStorage.setItem("nwTheme", mode);
  } catch {}
};
function filterList(root, label) {
  const box = document.createElement("div");
  box.className = "filter";
  box.innerHTML =
    ico("search") +
    `<input type="search" aria-label="${label}" placeholder="${label}"><kbd>⌘ K</kbd>`;
  const list = root.querySelectorAll(".line");
  if (!list.length) return;
  root.prepend(box);
  box.querySelector("input").oninput = (e) => {
    for (const item of list)
      item.hidden = !item.textContent
        .toLocaleLowerCase()
        .includes(e.target.value.trim().toLocaleLowerCase());
  };
}
document.addEventListener("keydown", (e) => {
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") {
    const input = [...document.querySelectorAll(".filter input")].find((x) => !x.closest("details:not([open])")) || $("aside input");
    if (input) {
      e.preventDefault();
      input.focus();
      input.select();
    }
  }
});

const btn = (label, action, id = "", css = "") =>
  `<button type="button" data-do="${action}" data-id="${id}" class="${css}">${ico(label.includes("Aktualisieren") ? "refresh" : action === "next" ? "" : action)}${esc(label)}</button>`;
const field = (name, label, type = "text") =>
  `<input name="${name}" placeholder="${label}" aria-label="${label}" required type="${type}" ${type === "password" ? 'minlength="12" maxlength="256"' : 'maxlength="150"'}>`;
// Without a title the page is named after today, as in the app.
const pageTitle = '<input name="title" placeholder="Titel (ohne Titel: Datum)" aria-label="Titel der Seite" maxlength="150">';
const today = () => new Date().toLocaleDateString("de-DE", { weekday: "long", day: "numeric", month: "long", year: "numeric" });
const form = (action, body, label) =>
  `<form data-form="${action}">${body}<button type="submit">${label}</button></form>`;
let user,
  staff,
  cid,
  cur = "",
  courses = [],
  own = [],
  course,
  users = [],
  dirty = false,
  timer,
  editor,
  locked = false,
  archived = false,
  license;
const msg = (t) => ($("#notice").textContent = t || "");
async function api(op, data = {}) {
  const r = await fetch("/api", {
    method: "POST",
    headers: { "Content-Type": "application/json", "X-Inkadium": "1" },
    body: JSON.stringify({ op, api: 2, ...data }),
  });
  const v = await r.json();
  if (!r.ok) throw Object.assign(Error(v.error), { status: r.status });
  return v;
}
async function run(fn) {
  if (locked) return;
  locked = true;
  document.body.setAttribute("aria-busy", "true");
  msg();
  try {
    await fn();
  } catch (e) {
    msg(e.message);
  } finally {
    locked = false;
    document.body.removeAttribute("aria-busy");
  }
}
function leave() {
  if ((dirty || editor?.note?.pending()) && !confirm("Ungesicherte Änderungen verwerfen?")) return false;
  clearTimeout(timer);
  if (dirty) editor?.forget();
  dirty = false;
  editor = null;
  return true;
}
window.onbeforeunload = (e) => {
  if (dirty || editor?.note?.pending()) {
    editor?.backup();
    e.preventDefault();
    e.returnValue = true;
  }
};
function login() {
  endShow();
  nav.innerHTML = "";
  document.body.dataset.page = "login";
  main.innerHTML = `<div class="entrance"><div class="scene">${art}<div class="caption">Inkadium</div><div class="subline">Dein digitales Notizbuch</div></div>
 <article class="login">

 <h1>Anmelden</h1><p>Mit deinem Inkadium-Konto.</p>
 <form data-form="login">
 <label>Benutzername<span>${ico("user")}<input name="login" autocomplete="username" autocapitalize="none" placeholder="Benutzername oder E-Mail" required maxlength="150"></span></label>
 <label>Passwort<span>${ico("key")}<input name="password" type="password" autocomplete="current-password" placeholder="Dein Passwort" required minlength="12" maxlength="256"><button type="button" id="reveal" aria-label="Passwort anzeigen">${ico("eye")}</button></span></label>
 <button type="submit">Anmelden ${ico("next")}</button>
 </form>
 <p id="signup" hidden><a href="/registrieren">Konto erstellen</a></p>
 <p><a href="/code">Mit einem Code ansehen, ohne Konto</a></p>
 <details><summary>Hilfe bei der Anmeldung</summary>Mit E-Mail-Adresse angemeldet? <a href="/konto#vergessen">Neues Passwort anfordern</a>. Zugangsdaten einer Schule vergibt deren Administration und setzt auch vergessene Passwörter zurück.</details>
 <p class="legal"><a href="/impressum">Impressum</a> · <a href="/datenschutz">Datenschutz</a> · <a href="/agb">AGB</a></p>
 </article></div>`;
  api("site").then((s) => s.signup && $("#signup")?.removeAttribute("hidden"), () => {});
  $("#reveal").onclick = (e) => {
    const b = e.currentTarget,
      i = b.previousElementSibling,
      hidden = i.type === "password";
    i.type = hidden ? "text" : "password";
    b.innerHTML = ico(hidden ? "hide" : "eye");
    b.setAttribute(
      "aria-label",
      hidden ? "Passwort verbergen" : "Passwort anzeigen",
    );
  };
}
function password() {
  document.body.dataset.page = "password";
  main.innerHTML =
    '<article class="login"><h2>Passwort ändern</h2><p>Mindestens 12 Zeichen verwenden.</p>' +
    form(
      "password",
      field("current", "Aktuelles Passwort", "password") +
        field("password", "Neues Passwort", "password"),
      "Passwort speichern",
    ) +
    "</article>";
}
async function start(v) {
  user = v.user;
  license = v.license;
  staff = user.role !== "student";
  cid = course = null;
  cur = "";
  nav.innerHTML =
    `<span class="profile">${esc(user.name)}</span>` +
    (user.reset
      ? ""
      : btn("Kurse", "home") +
        (staff ? btn("Nutzer", "users") : "") +
        btn("Passwort", "password") +
        '<a class="button" href="/konto">Konto</a>' +
        (user.operator ? '<a class="button" href="/verwaltung">Verwaltung</a>' : "")) +
    btn("Abmelden", "logout");
  if (user.reset) return password();
  await follow();
}
// The way into the app, in the browser.
const inApp = () => license?.features.includes("webapp");
const webapp = () =>
  inApp() ? '<a class="button primary webapp" href="/app/">Zum Schreibheft</a>' : "";
// Opens the address of the page. Without a course the server knows where the node is.
async function follow() {
  let [id, key = ""] = location.hash.slice(1).split("/");
  if (id && !key) {
    const list = (await api("courses")).courses.concat(staff ? (await api("courses", { archived: true })).courses : []);
    if (!list.some((c) => c.id === id))
      [id, key] = await api("find", { id }).then((v) => [v.course, id], (e) => (msg(e.message), ["", ""]));
  }
  await load(id || undefined);
  if (key && !exists(key)) msg("Nicht freigegeben.");
  await go(key);
}
async function accounts() {
  document.body.dataset.page = "users";
  users = (await api("users")).users;
  const admin = user.role === "admin";
  main.innerHTML =
    `<h1>${admin ? "Nutzerverwaltung" : "Schülerkonten"}</h1><article>${picker()}<div id="reset"></div></article>` +
    (admin
      ? "<article><h2>Einzelnes Konto mit eigenem Benutzernamen</h2>" +
        form(
          "createUser",
          field("name", "Anzeigename") +
            field("login", "Benutzername") +
            '<select name="role" aria-label="Rolle"><option value="teacher">Lehrkraft</option><option value="student">Schüler/in</option></select>' +
            field("password", "Startpasswort (12+)", "password"),
          "Konto anlegen",
        ) + "</article>"
      : "");
  drawHits();
}
// Finds people by name, login and class. Used for the accounts and for the members of a course.
const seek = { text: "", cls: "" };
const plain = (t) => t.toLocaleLowerCase("de").normalize("NFD").replace(/\p{M}/gu, "");
const inCourse = () => document.body.dataset.page === "home";
const isMember = (u) => course.members.some((m) => m.id === u.id);
function picker() {
  const classes = [...new Set(users.map((u) => u.class).filter(Boolean))]
    .sort((a, b) => a.localeCompare(b, "de", { numeric: true }));
  if (!classes.includes(seek.cls)) seek.cls = "";
  return `<div class="row"><div class="filter grow">${ico("search")}<input type="search" id="seek" autocomplete="off" aria-label="Name, Benutzername oder Klasse suchen" placeholder="Name, Benutzername oder Klasse suchen" value="${esc(seek.text)}"></div>
    ${classes.length ? `<select id="seekClass" aria-label="Klasse"><option value="">Alle Klassen</option>${classes.map((c) => `<option ${c === seek.cls ? "selected" : ""}>${esc(c)}</option>`).join("")}</select>` : ""}
    ${btn("Neues Schülerkonto …", "newPupil")}${btn("Liste einfügen …", "importPupils")}</div><div id="hits" aria-live="polite"></div>`;
}
function matches() {
  const words = plain(seek.text).split(/\s+/).filter(Boolean);
  return users.filter((u) => {
    if (inCourse() && (u.role === "admin" || u.id === course.course.owner)) return false;
    // Without a search the course shows who is in it.
    if (inCourse() && !words.length && !seek.cls) return isMember(u);
    const t = plain(`${u.name} ${u.login} ${u.class}`);
    return (!seek.cls || u.class === seek.cls) && words.every((w) => t.includes(w));
  });
}
const missing = () => matches().filter((u) => u.role === "student" && !u.disabled && !isMember(u));
function drawHits() {
  const box = $("#hits");
  if (!box) return;
  const list = matches(), admin = user.role === "admin", most = 50;
  const buttons = (u) => {
    if (inCourse()) return isMember(u) ? (u.role === "student" && !u.disabled && !archived ? btn("Passwort zurücksetzen", "resetPupil", u.id) : "") + btn("Entfernen", "member", u.id) : u.disabled ? "" : btn("Hinzufügen", "member", u.id, "primary");
    if (!admin || u.role === "admin") return "";
    return (u.role === "student" ? btn("Klasse …", "setClass", u.id) : "") +
      btn(u.disabled ? "Aktivieren" : "Sperren", "disable", u.id) + btn("Passwort zurücksetzen", "reset", u.id) + btn("Löschen …", "deleteUser", u.id);
  };
  const open = inCourse() && (seek.text.trim() || seek.cls) ? missing().length : 0;
  box.innerHTML =
    (open > 1 ? `<div class="row line"><span class="grow">${list.length} Treffer</span>${btn(`Alle ${open} hinzufügen`, "addAll", "", "primary")}</div>` : "") +
    list.slice(0, most).map((u) =>
      `<div class="row line"><span class="grow"><strong>${esc(u.name)}</strong>${u.class ? " · " + esc(u.class) : ""}<br><small>${esc(u.login)}${u.role === "student" ? "" : " · " + roles[u.role]}${u.disabled ? " · gesperrt" : u.reset ? " · Startpasswort aktiv" : ""}</small></span>${buttons(u)}</div>`).join("") +
    (list.length > most ? `<p class="muted">${most} von ${list.length} angezeigt. Suche eingrenzen, um weitere zu sehen.</p>` : "") +
    (list.length ? "" : `<p class="muted">${seek.text.trim() || seek.cls ? "Niemand gefunden." : inCourse() ? "Noch niemand im Kurs. Namen oder Klasse suchen." : "Noch keine Konten."}</p>`);
}
document.addEventListener("input", (e) => {
  if (e.target.id === "seek") seek.text = e.target.value;
  else if (e.target.id === "seekClass") seek.cls = e.target.value;
  else return;
  drawHits();
});
// Draws the current page again, ready for the next name.
async function again() {
  const kept = [...main.querySelectorAll("details[data-key][open]")].map((x) => x.dataset.key);
  await (inCourse() ? home() : accounts());
  for (const x of main.querySelectorAll("details[data-key]")) x.open = kept.includes(x.dataset.key);
  $("#seek")?.focus();
  $("#seek")?.select();
}
const classField = (value) =>
  `<label>Klasse<input name="class" maxlength="20" autocomplete="off" value="${esc(value)}"></label>`;
async function newPupil() {
  const data = await ask(
    "Neues Schülerkonto",
    `<label>Vor- und Nachname<input name="name" required maxlength="150" autocomplete="off" value="${esc(matches().length ? "" : seek.text.trim())}"></label>${classField(seek.cls)}
     <p class="muted">Benutzername und Startpasswort entstehen automatisch.${inCourse() ? " Das Konto kommt gleich in diesen Kurs." : ""}</p>`,
    "Konto anlegen",
  );
  if (!data) return;
  const args = { course: inCourse() ? cid : undefined, list: [{ name: data.get("name"), class: data.get("class") }] };
  let [p] = (await api("createUsers", args)).list;
  if (p.known) {
    const more = await ask(
      "Dieses Konto gibt es schon",
      `<p>${esc(p.name)} · ${esc(p.class || "ohne Klasse")}${p.login ? " · " + esc(p.login) : ""}</p><p>${inCourse() && !p.unclear ? "Das vorhandene Konto ist jetzt im Kurs. " : ""}Ist eine andere Person mit gleichem Namen gemeint?</p>`,
      "Weiteres Konto anlegen",
    );
    if (!more) return again();
    [p] = (await api("createUsers", { ...args, again: true })).list;
  }
  seek.text = "";
  await handOut([p]);
  await again();
}
const layouts = [["nk", "Name · Klasse"], ["lfk", "Nachname · Vorname · Klasse"], ["flk", "Vorname · Nachname · Klasse"]];
function readPupils(text, layout, cls) {
  return text.split(/\r?\n/).map((l) => l.split(/[\t;]/).map((c) => c.trim().replace(/^"(.*)"$/, "$1").trim()))
    .filter((c, i) => c.some(Boolean) && !(i === 0 && c.some((x) => /^(klasse|name|nachname)$/i.test(x))))
    .map((c) => ({
      name: layout === "nk" ? c[0] : (layout === "lfk" ? [c[1], c[0]] : [c[0], c[1]]).filter(Boolean).join(" "),
      class: c[layout === "nk" ? 1 : 2] || cls,
    }));
}
async function importPupils() {
  const admin = user.role === "admin", target = inCourse() ? cid : undefined;
  const data = await ask(
    "Liste einfügen",
    `<p class="muted">Zeilen aus Excel oder einer Textdatei einfügen, eine Person je Zeile.${target ? " Alle kommen gleich in diesen Kurs." : ""}</p>
     <label>Spalten<select name="layout">${layouts.map(([v, t]) => `<option value="${v}">${t}</option>`).join("")}</select></label>
     <label>Liste<textarea name="text" required rows="8" placeholder="Anna Muster&#9;7b"></textarea></label>
     <label>Klasse, falls die Spalte fehlt<input name="class" maxlength="20" autocomplete="off"></label>
     ${admin ? box("move", "1", "Klasse vorhandener Konten auf den Stand der Liste bringen (Schuljahreswechsel)") : ""}`,
  );
  if (!data) return;
  const list = readPupils(data.get("text"), data.get("layout"), data.get("class").trim());
  const wrong = list.find((p) => !p.name || p.name.length > 150 || p.class.length > 20);
  if (!list.length || wrong) throw Error(wrong ? `Zeile nicht lesbar: ${wrong.name || "ohne Name"} ${wrong.class}` : "Die Liste ist leer.");
  const ok = await ask(
    `${list.length} ${list.length === 1 ? "Person" : "Personen"} erkannt`,
    `<p>Stimmen Name und Klasse?</p><ul>${list.slice(0, 5).map((p) => `<li><strong>${esc(p.name)}</strong> · ${esc(p.class || "ohne Klasse")}</li>`).join("")}</ul>${list.length > 5 ? `<p class="muted">und ${list.length - 5} weitere</p>` : ""}`,
    "Anlegen",
  );
  if (!ok) return;
  const done = [];
  let error;
  try {
    for (let i = 0; i < list.length; i += 25) {
      msg(`${i} von ${list.length} bearbeitet. Bitte das Fenster offen lassen.`);
      done.push(...(await api("createUsers", { course: target, move: data.has("move"), list: list.slice(i, i + 25) })).list);
    }
    msg("");
  } catch (e) {
    error = `Nach ${done.length} von ${list.length} abgebrochen: ${e.message} Dieselbe Liste noch einmal einfügen, vorhandene Konten werden erkannt.`;
  }
  await handOut(done, error);
  await again();
}
// For Excel in German: semicolons, a mark for UTF-8, and nothing that is taken for a formula.
function csv(rows) {
  const cell = (t) => '"' + String(t ?? "").replace(/^[=+@-]/, "'$&").replaceAll('"', '""') + '"';
  return new Blob(["\ufeff" + rows.map((r) => r.map(cell).join(";")).join("\r\n")], { type: "text/csv" });
}
// First passwords are shown once, afterwards they can only be reset.
async function handOut(list, error) {
  const made = list.filter((p) => p.password), unclear = list.filter((p) => p.unclear), known = list.length - made.length - unclear.length;
  const url = URL.createObjectURL(csv([["Name", "Klasse", "Benutzername", "Startpasswort"], ...made.map((p) => [p.name, p.class, p.login, p.password])]));
  await ask(
    made.length === 1 ? "Konto angelegt" : `${made.length} Konten angelegt`,
    (error ? `<p><strong>${esc(error)}</strong></p>` : "") +
      (made.length
        ? `<p>Startpasswörter erscheinen nur jetzt. Beim ersten Anmelden im Browser wählt jede Person ein eigenes.</p>
          <div class="people"><table><tr><th>Name</th><th>Klasse</th><th>Benutzername</th><th>Startpasswort</th></tr>${made.map((p) => `<tr><td>${esc(p.name)}</td><td>${esc(p.class)}</td><td>${esc(p.login)}</td><td><code>${esc(p.password)}</code></td></tr>`).join("")}</table></div>
          <p><a href="${url}" download="Zugangsdaten.csv">Zugangsdaten für Excel speichern</a></p>`
        : "") +
      (known ? `<p>${known} schon vorhanden${inCourse() ? " und jetzt im Kurs" : ""}.</p>` : "") +
      (unclear.length ? `<p>Nicht zugeordnet, weil es den Namen in anderer Klasse, mehrfach oder gesperrt gibt:</p><ul>${unclear.map((p) => `<li>${esc(p.name)} · vorhanden in ${esc(p.class)}</li>`).join("")}</ul>` : ""),
    "Fertig",
  );
  URL.revokeObjectURL(url);
}
const kinds = { book: "Heft", folder: "Ordner", section: "Abschnitt", page: "Seite" };
const areas = { library: "Inhaltsbibliothek", prep: "Vorbereitung" };
Object.assign(paths, {
  book: paths.course,
  folder: "M3 6h7l2 3h9v11H3z",
  page: "M6 3h9l4 4v14H6zM14 3v5h5",
  archiveList: "M3 4h18v5H3zM5 9v11h14V9M10 13h4",
  link: "M10 14a4 4 0 0 0 6 0l3-3a4 4 0 0 0-6-6l-1 1M14 10a4 4 0 0 0-6 0l-3 3a4 4 0 0 0 6 6l1-1",
});
const stored = (key) => {
  try {
    return JSON.parse(localStorage.getItem(key)) ?? [];
  } catch {
    return [];
  }
};
const open = new Set(stored("nwOpen"));
function toggle(key, on = !open.has(key)) {
  on ? open.add(key) : open.delete(key);
  try {
    localStorage.setItem("nwOpen", JSON.stringify([...open]));
  } catch {}
}
// A place is a node, an area ("library", "prep"), a student book ("book:ID") or "" for the course.
// Lookups for one loaded course; a course has thousands of nodes.
const indexes = new WeakMap();
function index() {
  let i = indexes.get(course);
  if (i) return i;
  indexes.set(course, (i = { ids: new Map(), kids: new Map() }));
  for (const n of course.nodes) {
    i.ids.set(n.id, n);
    const key = placeOf(n);
    if (!i.kids.has(key)) i.kids.set(key, []);
    i.kids.get(key).push(n);
  }
  return i;
}
const node = (id) => index().ids.get(id);
const person = (id) => course.members.find((m) => m.id === id)?.name ?? "";
const pupils = () => course.members.filter((m) => m.role === "student");
const placeOf = (n) => n.parent ?? (n.owner ? "book:" + n.owner : n.area);
const kids = (key) => index().kids.get(key) ?? [];
const exists = (key) =>
  !!course && !!key && (key === "library" || (key === "prep" && staff) ||
  (key?.startsWith("book:") ? (staff ? pupils().some((m) => "book:" + m.id === key) : key === "book:" + user.id) : !!node(key)));
const inside = (key) => {
  const n = node(key);
  if (n) return { parent: n.id, area: n.area };
  return { parent: null, area: key.startsWith("book:") ? "student" : key };
};
const shapes = (key) => {
  const at = inside(key), n = node(key);
  return staff ? at.area !== "student" : at.area === "student" && (!n || n.owner === user.id);
};
const placeName = (key) =>
  areas[key] ?? (key.startsWith("book:") ? (staff ? person(key.slice(5)) : "Mein Heft") : node(key).title);
function trail(key) {
  const result = [];
  while (key) {
    result.unshift(key);
    const n = node(key);
    key = n ? placeOf(n) : null;
  }
  return result;
}
function below(key) {
  return kids(key).flatMap((n) => [n, ...below(n.id)]);
}
const address = (key) => location.origin + "/#" + cid + (key ? "/" + key : "");

const newMark = '<span class="new" aria-hidden="true"></span><span class="sr">neu</span>';
// Every place above a new page.
function freshPlaces() {
  const places = new Set();
  for (const n of course.nodes)
    if (n.fresh)
      for (let key = placeOf(n); key && !places.has(key); key = node(key) && placeOf(node(key))) places.add(key);
  return places;
}
const stateMarks = { submitted: "→", returned: "↺", reviewed: "✓" };
// Called only when a page is really on the screen.
async function markSeen(id) {
  const n = course && node(id);
  if (!n?.fresh || document.hidden) return;
  delete n.fresh;
  drawTree();
  await api("seen", { ids: [id] }).catch(() => {});
}
document.addEventListener("visibilitychange", () => editor && markSeen(editor.id));

// Due dates. Times from the server are seconds.
const nowS = () => Date.now() / 1000;
function when(s) {
  const d = new Date(s * 1000);
  return d.toLocaleString("de-DE", {
    weekday: "short", day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit",
    ...(d.getFullYear() !== new Date().getFullYear() && { year: "numeric" }),
  });
}
const unfinished = (n) => n.state === "open" || n.state === "returned";
const overdue = (n) => !!n.due && n.due < nowS() && unfinished(n);
const late = (n) => !!n.due && n.handed > n.due;
function dueHint(n) {
  const days = Math.round((new Date(n.due * 1000).setHours(0, 0, 0, 0) - new Date().setHours(0, 0, 0, 0)) / 864e5);
  if (overdue(n)) return days > -1 ? "seit heute überfällig" : days === -1 ? "seit gestern überfällig" : `seit ${-days} Tagen überfällig`;
  return !unfinished(n) ? "" : days === 0 ? "heute" : days === 1 ? "morgen" : "";
}
const dueLine = (n) =>
  [
    n.due ? "Frist " + when(n.due) : "",
    n.due ? dueHint(n) : "",
    n.handed && !unfinished(n) ? "abgegeben " + when(n.handed) : "",
    !unfinished(n) && late(n) ? "verspätet" : "",
    n.returned ? "zurückgegeben " + when(n.returned) : "",
    staff && n.points != null ? score(n.points, n.pointsOf) : "",
  ].filter(Boolean).join(" · ");
// Teachers also see whether somebody looked at a page that was not handed in.
const progress = (n) =>
  staff && n.owner && n.state === "open" ? (n.viewed ? "Angesehen" : "Nicht abgegeben")
    : n.state === "submitted" && late(n) ? "Verspätet abgegeben" : states[n.state];
const stateTags = (n) =>
  (overdue(n) ? '<span class="tag overdue">Überfällig</span>' : "") +
  (n.drafted ? '<span class="tag">Entwurf</span>' : "") +
  (n.state ? `<span class="tag ${n.state}">${progress(n)}</span>` : "");
const score = (x, most) => number(x) + " von " + number(most) + (most === 1 ? " Punkt" : " Punkten");
function dueFields(due) {
  const d = due && new Date(due * 1000 - new Date(due * 1000).getTimezoneOffset() * 6e4).toISOString();
  return `<div class="due"><label>Frist<input type="date" name="date" value="${d ? d.slice(0, 10) : ""}"></label><label>Uhrzeit<input type="time" name="time" value="${d ? d.slice(11, 16) : "23:59"}"></label></div>`;
}
// Date and time are meant in the time zone of the browser.
const dueValue = (data) =>
  data.get("date") ? Math.floor(new Date(data.get("date") + "T" + (data.get("time") || "23:59")).getTime() / 1000) : null;

// One task is all student pages from the same template, one per pupil, in the order of the name list.
function tasks() {
  const rank = new Map(pupils().map((m, i) => [m.id, i])), found = new Map();
  for (const n of course.nodes) {
    if (n.kind !== "page" || !n.source || !rank.has(n.owner)) continue;
    if (!found.has(n.source)) found.set(n.source, new Map());
    const copies = found.get(n.source);
    // After a new version was distributed, the submitted copy counts, and every one of them waits for an answer.
    const before = copies.get(n.owner) ?? [], waits = before[0]?.state === "submitted";
    if (!waits || n.state === "submitted") copies.set(n.owner, waits ? [...before, n] : [n]);
  }
  return [...found].map(([source, copies]) => {
    const list = [...copies.values()].flat().sort((a, b) => rank.get(a.owner) - rank.get(b.owner));
    const dues = [...new Set(list.map((n) => n.due ?? null))];
    const count = (f) => new Set(list.filter(f).map((n) => n.owner)).size;
    const pending = list.filter((n) => n.state === "submitted").length;
    const last = Math.max(0, ...dues);
    return {
      source, list, dues, pending, people: copies.size,
      title: node(source)?.title ?? list[0].title,
      due: Math.min(...dues.filter(Boolean), Infinity),
      handed: count((n) => !unfinished(n)),
      over: count(overdue),
      done: !pending && (list.every((n) => n.state === "reviewed") || (!!last && last < nowS() - 14 * 86400)),
    };
  }).sort((a, b) => !!b.pending - !!a.pending || (a.due === b.due ? a.title.localeCompare(b.title, "de", { numeric: true }) : a.due - b.due));
}
const taskCopies = (source) => tasks().find((t) => t.source === source)?.list ?? [];
function nextPending(list, id) {
  const i = list.findIndex((p) => p.id === id);
  return [...list.slice(i + 1), ...list.slice(0, Math.max(0, i))].find((p) => p.state === "submitted");
}
const openTasks = new Set();
const nameRows = (t) =>
  t.list.map((n) =>
    `<div class="row line"><input type="checkbox" name="chosen" value="${n.id}" aria-label="${esc(person(n.owner))} auswählen"><span class="grow"><strong>${esc(person(n.owner))}</strong>${n.fresh ? newMark : ""}<br><small>${esc(dueLine(n))}</small></span>${stateTags(n)}${btn("Öffnen", "go", n.id)}</div>`).join("") +
  `<div class="row bulk">${btn("Alle mit Abgabe oder Entwurf auswählen", "chooseReady", t.source)}${btn("Ausgewählte zur Überarbeitung …", "bulkReturned", t.source)}${btn("Ausgewählte zurückgeben …", "bulkReviewed", t.source, "primary")}</div>`;
// Several people at once. Nobody gets an empty answer to work that was never handed in.
const returnable = (n) => n.state === "submitted" || n.drafted;
async function bulk(source, state) {
  const box = $(`[data-task="${source}"]`);
  const ids = [...box.querySelectorAll("[name=chosen]:checked")].map((x) => x.value);
  if (!ids.length) throw Error("Zuerst Personen auswählen.");
  // What this browser still holds belongs to it.
  await sendDrafts(user.id, null, (d) => api("draftFeedback", d));
  const stuck = ids.filter((id) => unsent(user.id, id)).map(node).filter(Boolean);
  if (stuck.length) throw Error("Zuerst den Entwurf öffnen und klären: " + stuck.map((n) => person(n.owner)).join(", "));
  await load();
  const chosen = ids.map(node).filter(Boolean), ready = chosen.filter(returnable), rest = chosen.filter((n) => !returnable(n));
  const names = (list) => esc(list.map((n) => person(n.owner)).join(", "));
  const people = (n) => n + (n === 1 ? " Person" : " Personen");
  if (!ready.length) throw Error("Ohne Abgabe und ohne Entwurf gibt es nichts zurückzugeben.");
  const plain = ready.filter((n) => !n.drafted);
  const sure = await ask(
    `${ready.length === 1 ? "1 Arbeit" : ready.length + " Arbeiten"} ${state === "returned" ? "zur Überarbeitung " : ""}zurückgeben?`,
    `<p>${names(ready)}</p>` +
      (plain.length ? `<p class="muted">${people(plain.length)} ohne Text und Punkte: ${names(plain)}</p>` : "") +
      (rest.length ? `<p class="muted">Übersprungen, weil ohne Abgabe und ohne Entwurf: ${names(rest)}</p>` : ""),
    "Zurückgeben",
  );
  if (!sure) return;
  const done = await api("returnFeedback", { state, pages: ready.map((n) => ({ id: n.id, rev: n.rev, draft: n.draft, maximum: n.maximum })) });
  await home();
  msg(`An ${people(done.pages.length)} zurückgegeben.`);
}
async function changeMaximum(n) {
  const data = await ask(
    "Höchstpunktzahl",
    `<p>Gilt für alle Kopien dieser Aufgabe. Schon zurückgegebene Punkte bleiben, wie sie sind.</p><label>Punkte (leer = ohne Punkte)<input name="maximum" inputmode="decimal" maxlength="7" autocomplete="off" value="${n.maximum == null ? "" : number(n.maximum)}"></label>`,
    "Speichern",
  );
  if (!data) return false;
  const maximum = points(data.get("maximum"));
  if (Number.isNaN(maximum)) throw Error("Bitte eine Zahl eingeben.");
  await api("setMaximum", { id: n.id, maximum, before: n.maximum ?? null });
  return true;
}
function taskHTML(t) {
  const due = t.dues.length > 1 ? "Verschiedene Fristen" : t.dues[0] ? "Frist " + when(t.dues[0]) : "Ohne Frist";
  const open = openTasks.has(t.source);
  return `<div class="task"><div class="row"><span class="grow"><strong>${esc(t.title)}</strong><br><small>${due} · ${t.handed} von ${t.people} abgegeben${t.over ? `, ${t.over} überfällig` : ""}</small></span>${t.pending ? `<span class="tag submitted">${t.pending} zu korrigieren</span>${btn("Korrigieren", "correct", t.source, "primary")}` : ""}${btn("Frist …", "due", t.source)}${btn("Punkte …", "maximum", t.list[0].id)}${btn("Raster …", "rubric", t.list[0].id)}</div>
    <details data-key="task:${t.source}" data-task="${t.source}" ${open ? "open" : ""}><summary>Namen<span class="sr"> zu ${esc(t.title)}</span></summary><div>${open ? nameRows(t) : ""}</div></details></div>`;
}
// Name lists are only built when somebody opens them.
document.addEventListener("toggle", (e) => {
  const d = e.target, source = d.dataset?.task;
  if (!source) return;
  d.open ? openTasks.add(source) : openTasks.delete(source);
  const list = d.lastElementChild;
  if (d.open && !list.childElementCount) {
    const t = tasks().find((t) => t.source === source);
    if (t) list.innerHTML = nameRows(t);
  }
}, true);
// Everybody in one row, every task in one column, for the own records.
function saveOverview() {
  const all = tasks().sort((a, b) => a.due - b.due || a.title.localeCompare(b.title, "de", { numeric: true }));
  const text = (n) => (!n ? "" : overdue(n) ? "Überfällig" : states[n.state] + (!unfinished(n) && late(n) ? ", verspätet" : ""));
  const rows = [
    ["Name", ...all.map((t) => t.title)],
    ["Frist", ...all.map((t) => (t.dues.length > 1 ? "verschieden" : t.dues[0] ? new Date(t.dues[0] * 1000).toLocaleString("de-DE", { dateStyle: "short", timeStyle: "short" }) : ""))],
    ...pupils().map((m) => [m.name, ...all.map((t) => text(t.list.find((n) => n.owner === m.id)))]),
  ];
  const link = document.createElement("a");
  link.href = URL.createObjectURL(csv(rows));
  link.download = "Aufgaben.csv";
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 10000);
}
const fold = (key, label, body) => `<details data-key="${key}" class="older"><summary>${label}</summary>${body}</details>`;
function teacherTasksHTML() {
  const all = tasks(), active = all.filter((t) => !t.done), done = all.filter((t) => t.done);
  const pending = all.reduce((sum, t) => sum + t.pending, 0);
  return `<article><div class="row"><h2 class="grow">Aufgaben</h2>${all.length ? btn("Übersicht für Excel", "taskTable") : ""}</div>${all.length ? `<p>${pending ? `<strong>${pending} ${pending === 1 ? "Abgabe" : "Abgaben"} zu korrigieren</strong>` : "Nichts zu korrigieren."}</p>` : '<p class="muted">Noch nichts verteilt.</p>'}
    ${active.map(taskHTML).join("")}${done.length ? fold("erledigt", `Erledigte und ältere Aufgaben · ${done.length}`, done.map(taskHTML).join("")) : ""}</article>`;
}
function myTasksHTML(list) {
  const marked = (n) => n.fresh || unfinished(n) || n.updated > nowS() - 7 * 86400;
  const by = (a, b) => (a.due ?? Infinity) - (b.due ?? Infinity) || b.updated - a.updated;
  const now = list.filter(marked).sort((a, b) => unfinished(b) - unfinished(a) || by(a, b));
  const older = list.filter((n) => !marked(n)).sort((a, b) => b.updated - a.updated);
  const row = (n) =>
    `<div class="row line mine ${overdue(n) ? "overdue" : n.state === "returned" ? "returned" : ""}"><span class="grow"><strong>${esc(n.title)}</strong>${n.fresh ? newMark : ""}<br><small>${esc(dueLine(n) || "Ohne Frist")}</small></span>${stateTags(n)}${btn("Öffnen", "go", n.id)}</div>`;
  return `<article><h2>Meine Aufgaben</h2>${now.map(row).join("") || '<p class="muted">Gerade ist nichts zu tun.</p>'}${older.length ? fold("fertig", `Früher abgegeben und zurückgegeben · ${older.length}`, older.map(row).join("")) : ""}</article>`;
}

// Feedback snippets of this account, kept on this device.
const snippetKey = () => "nwSnippets:" + user.id;
function snippets() {
  const list = stored(snippetKey());
  return Array.isArray(list) ? list.filter((x) => typeof x === "string" && x.trim()) : [];
}
const snippetsHTML = () =>
  `<div class="snippets" role="group" aria-label="Textbausteine">${snippets().map((t, i) =>
    `<span class="snippet"><button type="button" data-do="snippet" data-id="${i}" title="${esc(t)}">${esc(t.length > 60 ? t.slice(0, 57) + "…" : t)}</button><button type="button" data-do="unsnippet" data-id="${i}" aria-label="Textbaustein löschen: ${esc(t)}">✕</button></span>`).join("")}${btn("Als Textbaustein speichern", "keep")}</div>`;

function snippetAction(a, i) {
  const field = $("#feedback"), list = snippets();
  msg();
  if (a === "snippet") {
    const [from, to] = [field.selectionStart, field.selectionEnd];
    const gap = from && !/\s$/.test(field.value.slice(0, from)) ? " " : "";
    field.setRangeText(gap + list[i], from, to, "end");
    field.value = field.value.slice(0, field.maxLength);
    field.focus();
    return field.oninput();
  }
  if (a === "keep") {
    const text = (field.value.slice(field.selectionStart, field.selectionEnd) || field.value).trim().slice(0, 1000);
    if (!text) return msg("Zuerst einen Text in das Feld Rückmeldung schreiben.");
    if (list.includes(text)) return msg("Diesen Textbaustein gibt es schon.");
    list.push(text);
  } else {
    if (!confirm("Textbaustein „" + list[i].slice(0, 80) + "“ löschen?")) return;
    list.splice(i, 1);
  }
  try {
    localStorage.setItem(snippetKey(), JSON.stringify(list));
  } catch {
    return msg("Der Browser konnte den Textbaustein nicht speichern.");
  }
  $(".snippets").outerHTML = snippetsHTML();
  $(".snippets [data-do=keep]").focus();
}

function branchHTML(key, marked) {
  return kids(key)
    .map((n) => {
      const leaf = n.kind === "page";
      return (
        `<div class="leaf">${leaf ? "" : `<button class="fold" data-do="fold" data-id="${n.id}" aria-expanded="${open.has(n.id)}" aria-label="${esc(n.title)} auf- oder zuklappen"></button>`}` +
        `<button data-do="go" data-id="${n.id}" class="${n.id === cur ? "active" : ""}">${line(n.kind)}<span class="grow">${esc(n.title)}</span>${n.fresh || (!open.has(n.id) && marked.has(n.id)) ? newMark : ""}${stateMarks[n.state] ? `<span class="dot ${n.state}" title="${states[n.state]}" aria-hidden="true">${stateMarks[n.state]}</span><span class="sr">${states[n.state]}</span>` : ""}</button></div>` +
        (!leaf && open.has(n.id) ? `<div class="kids">${branchHTML(n.id, marked)}</div>` : "")
      );
    })
    .join("");
}
function rootHTML(key, label, marked, extra = "") {
  return (
    `<div class="leaf"><button class="fold" data-do="fold" data-id="${key}" aria-expanded="${open.has(key)}" aria-label="${esc(label)} auf- oder zuklappen"></button>` +
    `<button data-do="go" data-id="${key}" class="${key === cur ? "active" : ""}"><strong class="grow">${esc(label)}</strong>${!open.has(key) && marked.has(key) ? newMark : ""}${extra}</button></div>` +
    (open.has(key) ? `<div class="kids">${branchHTML(key, marked) || "<small>leer</small>"}</div>` : "")
  );
}
function treeHTML() {
  const handed = (m) => kids("book:" + m.id).length && below("book:" + m.id).filter((n) => n.state === "submitted").length;
  const marked = cid ? freshPlaces() : null;
  const listed = archived ? [...courses, { id: cid, title: course.course.title + " (Archiv)" }] : courses;
  return (
    (user.org ? `<h2>Kursnotizbücher</h2>` : own.length ? "" : "<h2>Meine Notizbücher</h2><small>Noch keine.</small>") +
    listed.map((c) =>
      `<button data-do="course" data-id="${c.id}" class="${c.id === cid && !cur ? "active" : ""}">${line("course")}<span class="grow">${esc(c.title)}</span>${c.waiting ? `<span class="tag submitted">${c.waiting}<span class="sr"> ${staff ? "zu korrigieren" : "zu erledigen"}</span></span>` : ""}</button>`).join("") +
    (staff ? btn("Archiv", "archiveList") : "") +
    (cid
      ? "<hr>" +
        `<div class="row foldall">${btn("Alle einklappen", "foldAll", "", "small")}${btn("Alle ausklappen", "unfoldAll", "", "small")}</div>` +
        rootHTML("library", areas.library, marked) +
        (staff
          ? rootHTML("prep", areas.prep, marked) +
            `<h3>Schülerhefte · ${pupils().length}</h3>` +
            pupils().map((m) => rootHTML("book:" + m.id, m.name, marked, handed(m) ? `<span class="tag submitted">${handed(m)}<span class="sr"> abgegeben</span></span>` : "")).join("")
          : rootHTML("book:" + user.id, "Mein Heft", marked))
      : "") +
    (own.length
      ? (user.org ? "<hr>" : "") + "<h2>Meine Notizbücher</h2>" +
        own.map((b) => `<a class="own" href="${inApp() ? "/app/#heft/" : "/heft#mein/"}${esc(b.id)}">${line("book")}<span class="grow">${esc(b.title)}</span></a>`).join("")
      : "") +
    (staff && license?.features.includes("courses") ? "<hr>" + form("createCourse", field("title", "Neuer Kurs"), "+ Kurs anlegen") : "")
  );
}
function drawTree() {
  const side = $("aside > div");
  if (side) side.innerHTML = treeHTML();
}
async function load(id = cid) {
  [courses, own] = await Promise.all([api("courses"), api(inApp() ? "books" : "webState")]).then(([c, w]) => [c.courses, w.books]);
  const active = courses.find((c) => c.id === id);
  // Teachers can still open an archived course by its address.
  const old = !active && id && staff ? (await api("courses", { archived: true })).courses.find((c) => c.id === id) : null;
  archived = !!old;
  cid = active?.id || old?.id || courses[0]?.id || null;
  if (staff) await sendDrafts(user.id, editor?.id, (d) => api("draftFeedback", d));
  course = cid ? await api("course", { course: cid }) : null;
}
// Shows the current place. Every place has its own address.
async function home() {
  await load();
  await show();
}
async function go(key) {
  cur = key ?? "";
  for (const k of trail(exists(cur) ? cur : "").slice(0, -1)) toggle(k, true);
  await show();
}
async function show() {
  clearTimeout(timer);
  editor = null;
  if (cur && !(course && exists(cur))) cur = "";
  const hash = cid ? "#" + cid + (cur ? "/" + cur : "") : "";
  if (location.hash !== hash) history.pushState(null, "", hash || "/");
  document.body.dataset.page = "home";
  // The tree keeps its scroll position.
  if (!$("#view"))
    main.innerHTML = `<div class="grid"><aside><details class="sidebar" ${matchMedia("(max-width: 800px)").matches ? "" : "open"}><summary>Notizbuch</summary></details><div></div></aside><section id="view"></section></div>`;
  drawTree();
  const view = $("#view");
  if (!cid) {
    view.innerHTML = !user.org
      ? `<article class="empty">${art}<h2>Deine Notizbücher</h2><p>Schreibe hier im Browser oder in der App auf Mac und iPad. Melde dich dort mit demselben Konto an.</p>${webapp()}</article>`
      : `<article class="empty">${art}<h2>Dein Kursbereich</h2><p>${staff ? "Erstelle deinen ersten Kurs und füge die Klasse hinzu." : "Dir wurde noch kein Kurs zugewiesen."}</p>${webapp()}</article>`;
    if (staff && license?.features.includes("courses")) {
      view.insertAdjacentHTML("beforeend", '<article><h2>Erster Kurs</h2><ol><li>Gib dem Kurs einen Namen, etwa „Chemie 9b“.</li><li>Füge unter „Schülerinnen und Schüler“ deine Klasse hinzu.</li><li>Lege in der Inhaltsbibliothek eine Seite an und wähle „Verteilen“.</li></ol>' + btn("Kurs benennen", "firstCourse", "", "primary") + '</article>');
    }
    return;
  }
  const n = node(cur);
  if (n?.kind === "page") return openPage(await api("page", { id: n.id }));
  view.innerHTML = cur ? placeHTML() : await courseHTML();
  drawHits();
  if (!cur) return;
  const list = view.querySelector(".contents");
  if (list) filterList(list, "In diesem Bereich suchen");
}
// Notebook, section and page as three named selections from left to right.
function crumbs() {
  const here = node(cur), place = here?.kind === "page" ? placeOf(here) : cur;
  const option = (value, text, chosen) => `<option value="${esc(value)}" ${value === chosen ? "selected" : ""}>${esc(text)}</option>`;
  const roots = ["library", ...(staff ? ["prep", ...pupils().map((m) => "book:" + m.id)] : ["book:" + user.id])];
  const places = roots.flatMap((key) => [key, ...below(key).filter((n) => n.kind !== "page").map((n) => n.id)]);
  const pages = place ? kids(place).filter((n) => n.kind === "page") : [];
  const pick = (kind, label, options, off) =>
    `<label>${label}<select data-place="${kind}" ${off ? "disabled" : ""}>${options}</select></label>`;
  const listed = archived ? [...courses, { id: cid, title: course.course.title + " (Archiv)" }] : courses;
  return `<details class="jump"><summary>Direkt zu Abschnitt oder Seite</summary><div class="crumbs">${pick("course", "Notizbuch", listed.map((c) => option(c.id, c.title, cid)).join(""))}<span aria-hidden="true">›</span>${
    pick("section", "Abschnitt", option("", "Übersicht", place) + places.map((k) => option(k, trail(k).map(placeName).join(" › "), place)).join(""))}<span aria-hidden="true">›</span>${
    pick("page", "Seite", option(place, !place ? "Erst Abschnitt wählen" : pages.length ? "Seite wählen" : "Keine Seiten", cur) + pages.map((n) => option(n.id, n.title, cur)).join(""), !pages.length)}</div></details>`;
}
function actions(key) {
  const n = node(key);
  if (!n) return "";
  const mine = shapes(key) && !n.fixed;
  return (
    btn("Link kopieren", "copy", key) +
    (staff && n.area !== "student" && !archived ? btn("Verteilen …", "distribute", key, "primary") + btn(n.shown ? "Code aktiv …" : "Mit Code zeigen …", "code", key) : "") +
    (staff && (n.area === "student" ? n.state : course.nodes.some((c) => c.source === key && c.owner)) ? btn("Frist …", "due", key) : "") +
    (mine ? btn("Umbenennen", "rename", key) + btn("Verschieben …", "move", key) + btn("Löschen", "remove", key) : "")
  );
}
function placeHTML() {
  const n = node(cur), list = kids(cur), may = shapes(cur);
  const note =
    cur === "library" && staff
      ? "Alles hier ist für den ganzen Kurs sichtbar."
      : cur === "prep"
        ? "Nur für Lehrkräfte dieses Kurses sichtbar. Verschieben in die Inhaltsbibliothek veröffentlicht."
        : cur === "book:" + user.id
          ? "Du und deine Lehrkräfte sehen dieses Heft."
          : "";
  const marked = freshPlaces();
  const add = may
    ? `<details class="add"><summary>＋ Neu</summary>` +
      (staff
        ? form("newPage", pageTitle + '<textarea name="body" placeholder="Arbeitsauftrag (optional)"></textarea><label>PDF oder Bild <input type="file" name="asset" accept="application/pdf,image/*"></label>', "Seite anlegen")
        : form("newPage", pageTitle, "Seite anlegen")) +
      (n?.kind === "section"
        ? ""
        : form("newNode", field("title", "Name") + `<select name="kind" aria-label="Art"><option value="section">Abschnitt</option><option value="folder">Ordner</option><option value="book">Heft</option></select>`, "Anlegen")) +
      "</details>"
    : "";
  return (
    crumbs() +
    `<div class="row banner"><div class="grow"><div class="eyebrow">${n ? kinds[n.kind] : "Bereich"}</div><h1>${esc(placeName(cur))}</h1></div>${actions(cur)}${btn("Aktualisieren", "home")}</div>` +
    (note ? `<p class="muted">${note}</p>` : "") + add +
    `<article class="contents">${
      list.map((k) =>
        `<div class="row line">${line(k.kind)}<span class="grow"><strong>${esc(k.title)}</strong>${k.fresh || marked.has(k.id) ? newMark : ""}${k.updated ? `<br><small>${esc(dueLine(k) || new Date(k.updated * 1000).toLocaleString("de-DE"))}</small>` : ""}</span>${stateTags(k)}${k.correction ? '<span class="tag">Korrektur</span>' : ""}${k.shown ? '<span class="tag">Code aktiv</span>' : ""}${btn("Öffnen", "go", k.id)}</div>`,
      ).join("") || "Noch keine Inhalte."
    }</article>` + statusHTML(cur)
  );
}
let groupFilter = "";
// Who received a template and how far the work is.
function statusHTML(key) {
  if (!staff || !node(key) || node(key).area === "student") return "";
  const sources = new Set([key, ...below(key).map((n) => n.id)]);
  const here = new Set(pupils().map((m) => m.id));
  const all = course.nodes.filter((n) => n.kind === "page" && sources.has(n.source) && here.has(n.owner));
  if (!all.length) return "";
  const group = course.groups.find((g) => g.id === groupFilter);
  const list = all.filter((n) => !group || group.members.includes(n.owner));
  const count = (s) => list.filter((n) => n.state === s).length;
  return `<article class="status"><div class="row"><h2 class="grow">Verteilt · ${list.length}</h2>${course.groups.length ? `<select id="groupFilter" aria-label="Nach Gruppe filtern"><option value="">Alle</option>${course.groups.map((g) => `<option value="${g.id}" ${g.id === groupFilter ? "selected" : ""}>${esc(g.title)}</option>`).join("")}</select>` : ""}</div>
   <p>${Object.keys(states).map((s) => count(s) + " " + states[s].toLowerCase()).join(" · ")}</p>
   ${list.map((n) => `<div class="row line"><span class="grow"><strong>${esc(person(n.owner))}</strong> · ${esc(n.title)}${n.fresh ? newMark : ""}<br><small>${esc(dueLine(n))}</small></span>${stateTags(n)}${btn("Öffnen", "go", n.id)}</div>`).join("")}</article>`;
}
const ownsCourse = () => user.role === "admin" || course.course.owner === user.id;
function manageHTML() {
  const may = ownsCourse();
  const co = course.members.filter((m) => m.role === "teacher" && m.id !== course.course.owner);
  return `<details data-key="verwalten"><summary>Kurs verwalten</summary>
    <div class="row">${may ? btn("Umbenennen …", "renameCourse") : ""}${btn("Für neues Schuljahr kopieren …", "copyCourse")}${may && !archived ? btn("Kurs archivieren", "archive", cid) : ""}</div>
    <h3>Weitere Lehrkräfte</h3>${co.map((m) => `<div class="row line"><span class="grow"><strong>${esc(m.name)}</strong></span>${may ? btn("Herausnehmen", "dropTeacher", m.id) : ""}</div>`).join("") || '<p class="muted">Keine.</p>'}
    ${may ? btn("Lehrkraft hinzufügen …", "addTeacher") : '<p class="muted">Umbenennen, Archivieren und Lehrkräfte verwaltet, wem der Kurs gehört, oder die Administration.</p>'}</details>`;
}
async function courseHTML() {
  const head = crumbs() + `<div class="row banner"><div class="grow"><div class="eyebrow">KURSNOTIZBUCH${archived ? " · ARCHIV" : ""}</div><h1>${esc(course.course.title)}</h1></div>${archived && ownsCourse() ? btn("Zurückholen", "unarchive", cid) : ""}${webapp()}${btn("Aktualisieren", "home")}</div>` +
    (archived ? '<p class="warn">Dieser Kurs ist archiviert. Lernende haben keinen Zugriff, Verteilen und Codes sind nicht möglich.</p>' : "");
  const recent = (list, title, empty) =>
    `<article><h2>${title}</h2>${list.slice().sort((a, b) => b.updated - a.updated).slice(0, 8).map((n) => `<div class="row line"><span class="grow"><strong>${esc(n.title)}</strong>${staff && n.owner ? " · " + esc(person(n.owner)) : ""}${n.fresh ? newMark : ""}</span>${n.state ? `<span class="tag ${n.state}">${states[n.state]}</span>` : ""}${btn("Öffnen", "go", n.id)}</div>`).join("") || empty}</article>`;
  const pages = course.nodes.filter((n) => n.kind === "page");
  // Distributed pages are fixed; a date makes an own page a task, too.
  const isTask = (n) => n.owner && (n.fixed || n.due);
  if (!staff)
    return head + myTasksHTML(pages.filter(isTask)) +
      recent(pages.filter((n) => n.owner && !isTask(n)), "Mein Heft", "Noch keine eigenen Seiten.") +
      recent(pages.filter((n) => !n.owner), "Neu in der Inhaltsbibliothek", "Noch keine Inhalte.");
  const extra = pages.filter((n) => n.state === "submitted" && !n.source && exists("book:" + n.owner));
  users = (await api("users")).users;
  return (
    head +
    teacherTasksHTML() +
    (extra.length ? recent(extra, "Eigene Seiten zur Korrektur abgegeben", "") : "") +
    `<details data-key="klasse"><summary>Schülerinnen und Schüler · ${pupils().length}</summary>${picker()}</details>
    <details data-key="gruppen"><summary>Gruppen · ${course.groups.length}</summary><p class="muted">Lernende sehen Gruppen nicht.</p>${course.groups.map((g) => `<div class="row line"><span class="grow"><strong>${esc(g.title)}</strong><br><small>${esc(g.members.map(person).filter(Boolean).join(", ") || "ohne Mitglieder")}</small></span>${btn("Bearbeiten", "group", g.id)}${btn("Löschen", "ungroup", g.id)}</div>`).join("")}${btn("Neue Gruppe", "group", "", "primary")}</details>
    <details data-key="standard"><summary>Standardabschnitte im Schülerheft</summary><p class="muted">Jedes Schülerheft enthält diese Abschnitte, auch bei späterem Beitritt. Ein Name je Zeile.</p>${form("standards", `<textarea name="titles" aria-label="Standardabschnitte" required>${esc(course.standards.join("\n"))}</textarea>`, "Speichern")}</details>
    <details data-key="papierkorb"><summary>Kurspapierkorb · ${course.trash.length}</summary>${course.trash.map((n) => `<div class="row line"><span class="grow"><strong>${esc(n.title)}</strong> · ${kinds[n.kind]}<br><small>${esc(n.owner ? "Heft von " + (person(n.owner) || "ehemaligem Mitglied") : areas[n.area])} · gelöscht ${new Date(n.deleted * 1000).toLocaleDateString("de-DE")}</small></span>${btn("Zurückholen", "restore", n.id)}</div>`).join("") || "Leer."}</details>` +
    manageHTML()
  );
}
// Asks in a dialog. Resolves to the form data or null.
function ask(title, body, label = "Weiter") {
  return new Promise((done) => {
    const d = document.createElement("dialog");
    d.innerHTML = `<form method="dialog"><h2>${esc(title)}</h2>${body}<div class="row">${label === "Fertig" ? "" : `<button value="" formnovalidate>Abbrechen</button>`}<button value="ok" class="primary">${esc(label)}</button></div></form>`;
    // Enter must confirm, not press the first button.
    d.querySelector("form").onkeydown = (e) => {
      if (e.key === "Enter" && e.target.matches("input:not([type=checkbox])")) {
        e.preventDefault();
        d.querySelector("button[value=ok]").click();
      }
    };
    d.onclose = () => {
      const data = d.returnValue === "ok" ? new FormData(d.querySelector("form")) : null;
      d.remove();
      done(data);
    };
    for (const people of d.querySelectorAll(".people:has(label:nth-of-type(9)), .people[data-search]")) {
      const find = document.createElement("input");
      Object.assign(find, { type: "search", placeholder: "Namen suchen" });
      find.setAttribute("aria-label", "Namen suchen");
      find.oninput = () => {
        for (const l of people.querySelectorAll("label")) l.hidden = !plain(l.textContent).includes(plain(find.value.trim()));
      };
      // Enter in the search must not send the dialog.
      find.onkeydown = (e) => e.key === "Enter" && (e.preventDefault(), e.stopPropagation());
      people.before(find);
    }
    document.body.append(d);
    d.showModal();
    d.querySelector("input,select,textarea")?.focus();
  });
}
const box = (name, value, label, checked = false) =>
  `<label class="check"><input type="checkbox" name="${name}" value="${value}" ${checked ? "checked" : ""}>${esc(label)}</label>`;
async function move(n) {
  const no = new Set([n.id, ...below(n.id).map((x) => x.id)]);
  const spots = (key, depth) =>
    `<option value="${key}">${"\u2003".repeat(depth)}${esc(placeName(key))}</option>` +
    kids(key).filter((k) => k.kind !== "page" && !no.has(k.id) && (k.kind !== "section" || n.kind === "page"))
      .map((k) => spots(k.id, depth + 1)).join("");
  const roots = staff ? ["library", "prep"] : ["book:" + user.id];
  const data = await ask(
    "„" + n.title + "“ verschieben",
    `<label>Ziel<select name="to">${roots.map((r) => spots(r, 0)).join("")}</select></label><label>Position<select name="before"></select></label>`,
    "Verschieben",
  );
  return data;
}
async function moveTo(n) {
  // The position list depends on the chosen target.
  const update = () => {
    const to = document.querySelector("dialog [name=to]");
    document.querySelector("dialog [name=before]").innerHTML =
      '<option value="">Am Ende</option>' +
      kids(to.value).filter((k) => k.id !== n.id).map((k) => `<option value="${k.id}">Vor „${esc(k.title)}“</option>`).join("");
  };
  const wait = move(n);
  const to = document.querySelector("dialog [name=to]");
  to.value = placeOf(n);
  to.onchange = update;
  update();
  const data = await wait;
  if (!data) return;
  const at = inside(data.get("to"));
  if (n.area === "prep" && at.area === "library" &&
    !confirm("Danach ist „" + n.title + "“ mit allen Inhalten für den ganzen Kurs sichtbar. Veröffentlichen?")) return;
  await api("moveNode", { id: n.id, ...at, before: data.get("before") || undefined });
  await load();
  await go(n.id);
}
async function distribute(n) {
  const people = pupils().filter((m) => !m.disabled);
  if (!people.length) throw Error("Der Kurs hat noch keine Lernenden.");
  const choice = ask(
    "„" + n.title + "“ verteilen",
    `<fieldset><legend>Empfänger · <output aria-live="polite"></output></legend>${box("all", "1", "Alle im Kurs")}${course.groups.map((g) => box("groups", g.id, g.title + " (Gruppe)")).join("")}<div class="people">${people.map((m) => box("users", m.id, m.name)).join("")}</div></fieldset>` +
      (n.kind === "page"
        ? `<label>Zielabschnitt<input name="section" list="targets" required maxlength="150" value="${esc(course.standards[0])}"><datalist id="targets">${course.standards.map((s) => `<option value="${esc(s)}">`).join("")}</datalist></label><p class="muted">Fehlt der Abschnitt in einem Heft, wird er angelegt.</p>`
        : `<p class="muted">Die Gliederung wird oben im Schülerheft mit angelegt.</p>`) +
      dueFields() + '<p class="muted">Ohne Datum gibt es keine Frist.</p>' +
      box("fresh", "1", "Als neue Fassung verteilen, auch wenn schon eine Kopie da ist"),
  );
  recipients($("dialog"), course.groups);
  const data = await choice;
  if (!data) return;
  const args = {
    id: n.id, all: false, groups: [], users: data.getAll("users"),
    section: data.get("section") ?? undefined, fresh: data.has("fresh"), due: dueValue(data),
  };
  const plan = await api("distribute", { ...args, check: true });
  const all = plan.recipients, names = (list) => esc(list.map((r) => r.name).join(", "));
  const amount = (n, one, many) => n + " " + (n === 1 ? one : many);
  // A server that was not restarted yet only knows the total.
  const exact = all.every((r) => Number.isInteger(r.newCount));
  const getting = all.filter((r) => r.newCount), ready = all.filter((r) => !r.newCount);
  const persons = amount(all.length, "Person", "Personen");
  const sure = await ask(
    plan.count
      ? amount(plan.count, "neue Kopie", "neue Kopien") + (exact ? ` für ${getting.length} von ${persons}` : `, ${persons} ausgewählt`)
      : "Alle haben diese Seiten schon",
    (args.fresh ? "<p>Alle ausgewählten Personen bekommen weitere Kopien.</p>" : "") +
      (exact
        ? (getting.length ? `<ul class="getting">${getting.map((r) => `<li>${esc(r.name)} · ${amount(r.newCount, "Seite", "Seiten")}</li>`).join("")}</ul>` : "") +
          (ready.length ? `<details class="ready"><summary>${amount(ready.length, "Person hat", "Personen haben")} bereits alle ausgewählten Seiten</summary>${names(ready)}</details>` : "")
        : `<p><b>${persons} ausgewählt:</b> ${names(all)}</p>`) +
      '<p class="muted">Vorhandene Kopien bleiben unverändert.</p>' +
      (args.due ? `<p>Frist: <b>${when(args.due)}</b></p>` : "") +
      (plan.blocked.length ? `<p class="warn">Diese Seiten enthalten Links, die Lernende nicht öffnen können: ${esc(plan.blocked.join(", "))}</p>` : ""),
    plan.count ? "Verteilen" : "Schließen",
  );
  if (!sure || !plan.count) return;
  const result = await api("distribute", args);
  await home();
  // Somebody else may have distributed since the preview.
  msg((result.count ? amount(result.count, "neue Kopie", "neue Kopien") + " verteilt." : "Alle hatten diese Seiten schon.") + " Vorhandene Arbeiten sind unverändert.");
}
const spans = [[45, "45 Minuten"], [90, "90 Minuten"], [1440, "1 Tag"], [10080, "1 Woche"], [40320, "4 Wochen"]];
async function showCode(n) {
  const old = await api("code", { id: n.id });
  const time = (s) => new Date(s * 1000).toLocaleString("de-DE", { dateStyle: "medium", timeStyle: "short" });
  const local = new Date(Date.now() + 864e5 - new Date().getTimezoneOffset() * 6e4).toISOString().slice(0, 16);
  const wait = ask(
    "„" + n.title + "“ mit Code zeigen",
    (old.code
      ? `<p class="code"><b>${esc(old.code)}</b><br><small>gilt bis ${time(old.expires)} · ${esc(location.host)}/code</small></p>${box("end", "1", "Code jetzt beenden")}`
      : "") +
      `<p class="muted">Wer den Code kennt, kann ${n.kind === "page" ? "diese Seite" : "alles hierin, auch später Ergänztes,"} ohne Konto ansehen.${n.area === "prep" ? " Für den Kurs bleibt es in der Vorbereitung unsichtbar." : ""}</p>
      <label>Code (leer lassen für einen zufälligen)<input name="code" minlength="8" maxlength="50" autocomplete="off" value="${esc(old.code)}"></label>
      <label>Gültig<select name="span">${spans.map(([m, t]) => `<option value="${m}">${t}</option>`).join("")}<option value="">Bis zu einem Zeitpunkt …</option></select></label>
      <label hidden>Gültig bis<input type="datetime-local" name="until" value="${local}"></label>`,
    old.code ? "Übernehmen" : "Code erstellen",
  );
  const pick = document.querySelector("dialog [name=span]");
  pick.onchange = () => (document.querySelector("dialog [name=until]").closest("label").hidden = !!pick.value);
  const data = await wait;
  if (!data) return;
  if (data.has("end")) {
    await api("endCode", { id: n.id });
    await home();
    return msg("Der Code gilt nicht mehr.");
  }
  const minutes = Number(data.get("span"));
  const expires = Math.floor((minutes ? Date.now() + minutes * 6e4 : new Date(data.get("until")).getTime()) / 1000);
  const now = await api("setCode", { id: n.id, code: data.get("code") || undefined, expires });
  await home();
  await ask(
    "Code für „" + n.title + "“",
    `<p class="code"><b>${esc(now.code)}</b></p><p>Eingeben unter <b>${esc(location.host)}/code</b><br>Gilt bis ${time(now.expires)}.</p>`,
    "Fertig",
  );
}
// For a template the date applies to all its copies, for a student page to this one.
async function changeDue(id) {
  const n = node(id), single = n?.area === "student";
  const here = new Set(pupils().map((m) => m.id));
  const copies = single ? [n] : course.nodes.filter((c) => c.source === id && here.has(c.owner) && c.kind === "page");
  const dues = [...new Set(copies.map((c) => c.due ?? null))];
  const data = await ask(
    "Frist ändern",
    `<p>${esc(n?.title ?? copies[0]?.title)}${single ? " · " + esc(person(n.owner)) : ` · ${copies.length} ${copies.length === 1 ? "Kopie" : "Kopien"}`}</p>` +
      dueFields(dues.length === 1 ? dues[0] : null) + box("none", "1", "Keine Frist"),
    "Speichern",
  );
  if (!data) return false;
  const due = data.has("none") ? null : dueValue(data);
  if (!due && !data.has("none")) throw Error("Bitte ein Datum wählen oder „Keine Frist“ ankreuzen.");
  // A deleted template cannot be addressed any more.
  for (const target of n ? [id] : copies.map((c) => c.id)) await api("setDue", { id: target, due });
  return true;
}
async function resetPupil(u) {
  if (!confirm(`Neues Startpasswort für ${u.name}? Das alte gilt dann nicht mehr und die Person wird überall abgemeldet.`)) return;
  const p = await api("resetPupil", { course: cid, user: u.id });
  await ask(
    "Neues Startpasswort",
    `<p><strong>${esc(p.name)}</strong> · ${esc(p.login)}</p><p class="code"><b>${esc(p.password)}</b></p><p class="muted">Es erscheint nur jetzt. Bitte persönlich weitergeben, beim Anmelden wird ein eigenes gewählt.</p>`,
    "Fertig",
  );
  await again();
}
async function addTeacher() {
  const there = new Set([course.course.owner, ...course.members.map((m) => m.id)]);
  const list = (await api("teachers")).teachers.filter((t) => !there.has(t.id));
  if (!list.length) throw Error("Es gibt keine weitere Lehrkraft zum Hinzufügen.");
  const data = await ask(
    "Lehrkraft hinzufügen",
    `<p class="muted">Weitere Lehrkräfte sehen alle Schülerhefte, verteilen und korrigieren.</p><div class="people" data-search>${list.map((t) => box("users", t.id, t.name)).join("")}</div>`,
    "Hinzufügen",
  );
  for (const id of data?.getAll("users") ?? []) await api("coTeacher", { course: cid, user: id, add: true });
}
async function archiveList() {
  const list = (await api("courses", { archived: true })).courses;
  document.body.dataset.page = "archive";
  main.innerHTML = `<h1>Archiv</h1><article>${list.map((c) => `<div class="row line"><span class="grow"><strong>${esc(c.title)}</strong> · archiviert</span>${btn("Ansehen", "course", c.id)}${user.role === "admin" || c.owner === user.id ? btn("Zurückholen", "unarchive", c.id) + btn("Endgültig löschen …", "deleteCourse", c.id) : ""}</div>`).join("") || "Keine archivierten Kurse."}</article>`;
}
async function editGroup(g) {
  const data = await ask(
    g ? "Gruppe bearbeiten" : "Neue Gruppe",
    `<label>Name<input name="title" required maxlength="150" value="${esc(g?.title)}"></label><div class="people">${pupils().map((m) => box("members", m.id, m.name, g?.members.includes(m.id))).join("") || "Noch keine Lernenden im Kurs."}</div>`,
    "Speichern",
  );
  if (!data) return;
  // Former members stay in the group, so they are back when they return.
  await api("saveGroup", { course: cid, id: g?.id, title: data.get("title"), members: data.getAll("members") });
}
async function readFile({ title, body = "", asset }) {
  const pages = [];
  function page(canvas) {
    pages.push({
      title,
      body,
      image: canvas?.toDataURL("image/jpeg", 0.88) || "",
      landscape: canvas ? canvas.width > canvas.height : false,
    });
  }
  if (!asset?.size) page();
  else if (asset.type === "application/pdf" || /\.pdf$/i.test(asset.name)) {
    const pdf = await import("/pdf.mjs");
    pdf.GlobalWorkerOptions.workerSrc = "/pdf.worker.mjs";
    const doc = await pdf.getDocument({
      data: await asset.arrayBuffer(),
      isEvalSupported: false,
    }).promise;
    try {
      if (doc.numPages > 40) throw Error("Bitte maximal 40 Blätter auswählen.");
      for (let i = 1; i <= doc.numPages; i++) {
        msg("Lese PDF · " + i + " / " + doc.numPages);
        const p = await doc.getPage(i),
          v = p.getViewport({ scale: 1 }),
          viewport = p.getViewport({
            scale: 1800 / Math.max(v.width, v.height),
          });
        const canvas = document.createElement("canvas");
        canvas.width = viewport.width;
        canvas.height = viewport.height;
        await p.render({
          canvas,
          canvasContext: canvas.getContext("2d"),
          viewport,
        }).promise;
        page(canvas);
      }
      const landscape = majorityLandscape(pages.map((p) => p.landscape));
      for (const p of pages) p.landscape = landscape;
    } finally {
      await doc.destroy();
    }
  } else {
    const img = await createImageBitmap(asset),
      c = document.createElement("canvas"),
      k = Math.min(1, 1800 / Math.max(img.width, img.height));
    c.width = img.width * k;
    c.height = img.height * k;
    const ctx = c.getContext("2d");
    ctx.fillStyle = "white";
    ctx.fillRect(0, 0, c.width, c.height);
    ctx.drawImage(img, 0, 0, c.width, c.height);
    page(c);
    img.close();
  }
  return pages;
}
// What was given back, the latest first. Earlier answers stay readable.
function returnsHTML(list) {
  if (!list?.length) return "";
  const one = (r) =>
    `<div class="given"><small>${r.at ? "Zurückgegeben am " + when(r.at) : "Früher zurückgegeben"}${r.points === null ? "" : " · <strong>" + score(r.points, r.maximum) + "</strong>"}</small>${scoresHTML(r.scores, esc)}${r.text ? `<div class="body">${esc(r.text)}</div>` : ""}</div>`;
  return `<section class="returns"><b>Rückmeldung</b>${one(list[0])}${list.length > 1 ? `<details><summary>Frühere Rückmeldungen · ${list.length - 1}</summary>${list.slice(1).map(one).join("")}</details>` : ""}</section>`;
}
async function openPage(data) {
  const { page: job, pages, links, correction } = data,
    edit = !staff && job.owner === user.id && ["open", "returned"].includes(job.state),
    correcting = staff && job.area === "student";
  const content = data.content;
  const red = correction?.content ?? pages.map(() => ({ answer: "", strokes: [], texts: [] }));
  // The layer that the tools change.
  const layer = correcting ? red : content;
  const tools = edit || correcting;
  let index = 0,
    tool = "pen",
    background,
    version = 0,
    saving = false,
    history = [],
    zoom = 100;
  document.body.dataset.page = "work";
  const review = correcting;
  const here = node(job.id), mineSubmitted = !staff && job.owner === user.id && job.state === "submitted";
  const begun = correction && !correction.stale;
  const peers = correcting && here?.source ? taskCopies(here.source) : [];
  const pending = peers.filter((p) => p.state === "submitted");
  const at = peers.findIndex((n) => n.id === job.id);
  const step = (label, to) => (to ? btn(label, "peer", to.id) : btn(label, "peer").replace("<button", "<button disabled"));
  $("#view").innerHTML = `${crumbs()}${at < 0 ? "" : `<div class="row peers">${step("‹ Vorige Person", peers[at - 1])}<strong>${at + 1} von ${peers.length}</strong>${step("Nächste Person ›", peers[at + 1])}</div>`}<div class="row"><h2 class="grow">${esc(job.title)}${data.name ? " · " + esc(data.name) : ""}</h2>${here ? stateTags(here) : ""}<span id="status" role="status"></span>${edit ? btn("Sichern", "save") + btn("Abgeben", "submit", "", "primary") + btn("Kopie herunterladen", "backup") : ""}${mineSubmitted && !begun ? btn("Abgabe zurückziehen", "withdraw") : ""}</div>
 ${here && (here.due || here.handed) ? `<p class="muted">${esc(dueLine(here))}</p>` : ""}${mineSubmitted && begun ? '<p class="muted">Die Korrektur hat schon begonnen, die Abgabe bleibt bestehen.</p>' : ""}
 <div class="row pageActions">${actions(job.id)}</div>
 ${!staff && data.returns?.length ? "<article>" + returnsHTML(data.returns) + "</article>" : ""}
 ${correction?.stale ? '<p class="warn">Die Korrektur bezieht sich auf einen älteren Stand dieser Seite.</p>' : ""}
 <div class="${review ? "reviewGrid" : "workGrid"}"><article><p id="body" class="body"></p><div class="tools">${btn("‹ Voriges", "prev")}<b id="number"></b>${btn("Nächstes ›", "next")}${btn("− Kleiner", "out")}${btn("+ Größer", "in")}${tools ? (correcting ? "<b>Korrektur</b>" + btn("Anonym zeigen …", "anonymous") : "") + btn("Stift", "pen", "", "active") + btn("Text", "text") + '<input id="insertText" maxlength="1000" placeholder="Text eingeben, dann platzieren" hidden>' + btn("Radierer", "erase") + `<select id="rub" aria-label="Radiermodus" hidden><option value="10">Teilstück · Mittel</option><option value="4">Teilstück · Klein</option><option value="24">Teilstück · Groß</option><option value="0">Ganzer Strich</option></select><input type="color" value="${correcting ? "#c8102e" : "#000000"}" aria-label="Farbe"><input type="range" min="1" max="16" value="3" aria-label="Strichbreite">` + btn("Rückgängig", "undo") + btn("Leiste …", "custom") : ""}${correction ? box("layer", "1", "Korrektur zeigen", true) : ""}${btn("Drucken", "print")}</div>
 <div class="paper"><div class="sheet"><canvas width="1600" class="${tools ? "edit" : ""}"></canvas></div></div>${btn("⌖ Zentrieren", "center", "", "center")}<label>Antwort<textarea maxlength="50000" id="answers" ${edit ? "" : "readonly"}></textarea></label></article>
 ${review ? '<article class="reviewNote"><h2>Rückmeldung</h2><small id="noteStatus" role="status"></small><div id="clash" class="warn" hidden><strong>Andere Fassung auf dem Server</strong><p></p>' + btn("Andere übernehmen", "theirs") + " " + btn("Meine behalten", "ours") + '</div><textarea id="feedback" maxlength="10000" aria-label="Rückmeldung"></textarea><div class="row points">' +
    (data.rubric ? "" : (data.maximum === null ? "" : `<label>Punkte <input id="points" inputmode="decimal" maxlength="7" autocomplete="off"></label><span>von ${number(data.maximum)}</span>`) + btn(data.maximum === null ? "Punkte vergeben …" : "Ändern …", "most")) + (data.rubric === undefined ? "" : btn("Raster …", "rubric")) + "</div>" + (data.rubric ? gridHTML(data.rubric, esc) : "") + snippetsHTML() + btn("Zur Überarbeitung zurückgeben", "returned") + " " + btn("Zurückgeben", "reviewed", "", "primary") + returnsHTML(data.returns) + "</article>" : ""}</div>${statusHTML(job.id)}`;
  const canvas = $("canvas"),
    ctx = canvas.getContext("2d"),
    ans = $("#answers"),
    status = $("#status");
  if (review) $(".reviewNote").prepend(ans.closest("label"));
  if (at >= 0) {
    const select = document.createElement("select");
    select.setAttribute("aria-label", "Person wählen");
    for (const p of peers) select.add(new Option(person(p.owner) + " · " + progress(p), p.id, false, p.id === job.id));
    select.onchange = () => {
      const target = select.value;
      select.value = job.id;
      run(async () => { if (await settle()) await go(target); });
    };
    const counter = document.createElement("span");
    counter.textContent = pending.length + " offen";
    const queue = document.createElement("div");
    queue.className = "row reviewQueue";
    $(".peers").after(queue);
    queue.append(select, counter);
    const next = nextPending(peers, job.id);
    if (next) queue.insertAdjacentHTML("beforeend", btn("Nächste offene", "peer", next.id));
  }
  const toolbarKey = "inkadium:tools:" + user.id;
  const extras = { out: "Kleiner", in: "Größer", print: "Drucken", text: "Text" };
  function customize(hidden) {
    for (const key of Object.keys(extras)) {
      const b = $(`.tools [data-do="${key}"]`);
      if (b) b.hidden = hidden.includes(key);
    }
  }
  const hidden = stored(toolbarKey);
  if (tools && Array.isArray(hidden)) customize(hidden);
  const layerBox = $("[name=layer]");
  if (layerBox) layerBox.onchange = draw;
  function draw() {
    drawSheet(ctx, index, background);
  }
  function drawSheet(ctx, index, background, marked = true) {
    const { width: w, height: h } = ctx.canvas;
    ctx.fillStyle = "#fff";
    ctx.fillRect(0, 0, w, h);
    if (background) {
      const k = Math.min(w / background.width, h / background.height),
        a = background.width * k,
        b = background.height * k;
      ctx.drawImage(background, (w - a) / 2, (h - b) / 2, a, b);
    }
    ctx.lineJoin = ctx.lineCap = "round";
    drawLayer(ctx, content[index], w, h);
    if (marked && (correcting || correction)) if (layerBox?.checked ?? true) drawLayer(ctx, red[index], w, h, true);
  }
  const marks = new Map();
  function drawLayer(ctx, p, w, h, over = false) {
    // Corrections from the app may contain a transparent picture.
    if (over && marks.has(p)) ctx.drawImage(marks.get(p), 0, 0, w, h);
    for (const s of p.strokes) {
      ctx.strokeStyle = s.color;
      ctx.lineWidth = s.width * 2;
      ctx.beginPath();
      for (const [x, y] of s.points) ctx.lineTo(w * x, h * y);
      ctx.stroke();
    }
    ctx.textBaseline = "top";
    for (const t of p.texts) {
      ctx.fillStyle = t.color;
      ctx.font = t.size * 2 + "px system-ui";
      ctx.fillText(t.text, w * t.x, h * t.y);
    }
  }
  async function picture(i) {
    const src = content[i].snapshot || pages[i].image;
    let img = null;
    if (src) {
      img = new Image();
      img.src = src;
      await img.decode();
    }
    if (red[i].snapshot && !marks.has(red[i])) {
      const mark = new Image();
      mark.src = red[i].snapshot;
      await mark.decode();
      marks.set(red[i], mark);
    }
    return img;
  }
  const height = (i) => pages[i].landscape ? 1131 : 2263;
  async function printSheets() {
    if (pages.length === 1) return window.print();
    const box = document.createElement("div");
    box.className = "printSheets";
    const c = document.createElement("canvas");
    c.width = canvas.width;
    for (let i = 0; i < pages.length; i++) {
      c.height = height(i);
      drawSheet(c.getContext("2d"), i, await picture(i));
      const sheet = document.createElement("section"), img = new Image();
      img.src = c.toDataURL("image/jpeg", 0.92);
      await img.decode();
      sheet.append(job.title + " · Blatt " + (i + 1), document.createElement("br"), pages[i].body, img, content[i].answer);
      box.append(sheet);
    }
    document.body.append(box);
    addEventListener("afterprint", () => box.remove(), { once: true });
    window.print();
  }
  async function turn(i) {
    if (!pages[i]) return;
    background = await picture(i);
    index = i;
    history = [];
    canvas.height = height(i);
    $("#number").textContent = "Blatt " + (i + 1) + " / " + pages.length;
    $("#body").textContent = pages[i].body;
    ans.value = content[i].answer;
    const sheet = $(".sheet");
    sheet.querySelectorAll("a").forEach((a) => a.remove());
    for (const l of links.filter((l) => l.page === i)) {
      const a = document.createElement("a");
      a.href = "#" + (l.target ?? "");
      a.className = tools ? "corner" : "";
      a.textContent = tools ? "↗" : "";
      a.setAttribute("aria-label", "Link öffnen");
      Object.assign(a.style, { left: l.x * 100 + "%", top: l.y * 100 + "%" });
      if (!tools) Object.assign(a.style, { width: l.w * 100 + "%", height: l.h * 100 + "%" });
      a.onclick = (e) => {
        e.preventDefault();
        run(() => followLink(l.target));
      };
      sheet.append(a);
    }
    draw();
  }
  let correctionRev = correction?.rev ?? 0;
  const draftKey = "inkadium:work:" + user.id + ":" + job.id;
  const revision = () => correcting ? job.version + ":" + correctionRev : job.rev;
  let localTimer;
  function backup() {
    clearTimeout(localTimer);
    if (!dirty) return false;
    try {
      // Snapshots are unchanged by the editor and already belong to the server revision.
      sessionStorage.setItem(draftKey, JSON.stringify({ rev: revision(), rows: layer.map(({ answer, strokes, texts }) => ({ answer, strokes, texts })) }));
      return true;
    } catch { return false; }
  }
  function forget() {
    clearTimeout(localTimer);
    try { sessionStorage.removeItem(draftKey); } catch {}
  }
  function restore() {
    if (!tools) return;
    let draft;
    try { draft = JSON.parse(sessionStorage.getItem(draftKey)); } catch { return; }
    if (!draft) return;
    if (!Array.isArray(draft.rows) || !draft.rows.every((r) => Array.isArray(r?.strokes) && Array.isArray(r.texts))) return;
    if (draft.rev !== revision() || draft.rows.length !== layer.length) {
      status.textContent = "Abweichender Entwurf · ";
      const link = document.createElement("a");
      link.textContent = "Kopie herunterladen";
      link.download = "Entwurf.json";
      link.href = URL.createObjectURL(new Blob([JSON.stringify(draft.rows)], { type: "application/json" }));
      status.append(link);
      link.onclick = () => setTimeout(() => URL.revokeObjectURL(link.href), 3000);
      return;
    }
    draft.rows.forEach((r, i) => Object.assign(layer[i], r));
    changed();
    status.textContent = "Lokaler Entwurf wiederhergestellt";
  }
  async function save(submit = false) {
    if (saving) throw Error("Speicherung läuft. Bitte kurz warten.");
    saving = true;
    clearTimeout(timer);
    const stamp = version;
    try {
      status.textContent = "Sichere …";
      if (submit) {
        ans.readOnly = true;
        canvas.inert = true;
      }
      if (correcting) {
        correctionRev = (
          await api("correct", { id: job.id, rev: correctionRev, base: job.version, content: red })
        ).rev;
      } else
        Object.assign(job, await api("save", { id: job.id, content, rev: job.rev, submit }));
      if (stamp === version) {
        dirty = false;
        forget();
        status.textContent = "Gesichert";
      } else changed();
      if (submit) {
        editor = null;
        await home();
        msg("Abgegeben.");
      }
    } catch (e) {
      const local = backup();
      status.textContent = local ? "Lokal gesichert · Abgleich ausstehend" : "Nicht gesichert";
      if (dirty && e instanceof TypeError) {
        clearTimeout(timer);
        timer = setTimeout(retry, 8000);
      }
      ans.readOnly = !edit;
      canvas.inert = false;
      throw e;
    } finally {
      saving = false;
    }
  }
  function retry() {
    if (dirty && !saving && editor?.id === job.id) save().then(() => msg(), (e) => msg(e.message));
  }
  function changed() {
    dirty = true;
    version++;
    status.textContent = "Sichere …";
    clearTimeout(localTimer);
    localTimer = setTimeout(backup, 250);
    clearTimeout(timer);
    timer = setTimeout(() => {
      if (!saving) save().catch((e) => msg(e.message));
    }, 1500);
  }
  const note = $("#feedback");
  const grid = note && data.rubric ? scoreGrid($("#grid"), data.rubric) : null;
  const draft = note && feedbackDraft({
    user: user.id, job, draft: data.draft, legacy: "inkadium:feedback:" + user.id + ":" + job.id + ":" + job.version,
    text: note, score: $("#points"), grid, status: $("#noteStatus"), clash: $("#clash"),
    send: (d) => api("draftFeedback", d), fetch: async () => (await api("page", { id: job.id })).draft,
  });
  if (edit)
    ans.oninput = () => {
      content[index].answer = ans.value;
      changed();
    };
  const drawing = tools && courseDrawing({
    canvas, ctx, draw, changed, layerBox, correcting,
    page: () => layer[index], active: () => tool, busy: () => locked,
    remember(snapshot) {
      history.push(snapshot);
      if (history.length > 15) history.shift();
    },
  });
  editor = {
    note: draft, backup, retry, forget,
    saving: () => saving,
    save,
    id: job.id,
    stamp: () => [job.rev, correctionRev, job.state, data.feedbackID ?? 0].join(),
    readOnly: !edit,
    async action(a) {
      if (drawing?.busy?.()) return;
      if (a === "next" || a === "prev")
        return turn(index + (a === "next" ? 1 : -1));
      if (a === "in" || a === "out") {
        zoom = Math.min(300, Math.max(50, zoom + (a === "in" ? 25 : -25)));
        $(".sheet").style.width = zoom + "%";
      }
      if (a === "center") {
        zoom = 100;
        $(".sheet").style.width = "";
        $(".paper").scrollTo(0, 0);
        $(".paper").closest("article").scrollIntoView();
      }
      if (a === "print") return printSheets();
      if (a === "anonymous") {
        // Only the work of the pupil. The corrections are feedback and stay here.
        const sheet = document.createElement("canvas");
        sheet.width = canvas.width;
        sheet.height = height(index);
        const ctx = sheet.getContext("2d"), image = await picture(index);
        drawSheet(ctx, index, image, false);
        return previewShow(user.id, withAnswer(sheet, content[index].answer));
      }
      if (a === "rubric") {
        if (!(await draft.flush())) return;
        if (dirty) await save();
        if (!(await editRubric({ api, ask, esc, id: job.id }))) return;
        await load();
        return go(job.id);
      }
      if (a === "theirs" || a === "ours") return draft.choose(a === "theirs");
      if (a === "most") {
        if (!(await draft.flush())) return;
        if (dirty) await save();
        if (!(await changeMaximum({ id: job.id, maximum: data.maximum }))) return;
        await load();
        return go(job.id);
      }
      if (a === "custom") {
        const choices = await ask("Werkzeugleiste", Object.entries(extras).map(([key, label]) =>
          box("visible", key, label, !$(`.tools [data-do="${key}"]`).hidden)).join("") +
          "<p>B Stift · E Radierer · T Text · Strg/⌘ Z Rückgängig · Strg/⌘ S Sichern</p>", "Übernehmen");
        if (!choices) return;
        const hidden = Object.keys(extras).filter((k) => !choices.getAll("visible").includes(k));
        if (tool === "text" && hidden.includes("text")) await editor.action("pen");
        customize(hidden);
        localStorage.setItem(toolbarKey, JSON.stringify(hidden));
      }
      if (["pen", "text", "erase"].includes(a)) {
        $("#rub").hidden = a !== "erase";
        tool = a;
        $("#insertText").hidden = a !== "text";
        if (a === "text") $("#insertText").focus();
        document
          .querySelectorAll(".tools :is([data-do=pen], [data-do=text], [data-do=erase])")
          .forEach((b) => b.classList.toggle("active", b.dataset.do === tool));
      }
      if (a === "undo" && history.length) {
        Object.assign(layer[index], history.pop());
        draw();
        changed();
      }
      if (a === "backup") {
        const link = document.createElement("a");
        link.href = URL.createObjectURL(
          new Blob([JSON.stringify({ pages, content })], {
            type: "application/json",
          }),
        );
        link.download = "Arbeitsstand.json";
        link.click();
        setTimeout(() => URL.revokeObjectURL(link.href), 3000);
      }
      if (a === "withdraw" && confirm("Abgabe zurückziehen? Du kannst dann weiterarbeiten und musst erneut abgeben.")) {
        await api("withdraw", { id: job.id, rev: job.rev });
        editor = null;
        await home();
        msg("Abgabe zurückgezogen.");
      }
      if (
        a === "save" ||
        (a === "submit" && confirm("Jetzt verbindlich abgeben?"))
      )
        await save(a === "submit");
      if (["reviewed", "returned"].includes(a)) {
        if (saving) throw Error("Speicherung läuft. Bitte kurz warten.");
        if (dirty) await save();
        note.readOnly = true;
        grid?.lock(true);
        const scoreField = $("#points");
        if (scoreField) scoreField.readOnly = true;
        try {
          if (!(await draft.flush())) throw Error("Nicht zurückgegeben. " + $("#noteStatus").textContent);
          await api("returnFeedback", { state: a, pages: [{ id: job.id, rev: job.rev, draft: draft.rev(), maximum: data.maximum }] });
        } finally {
          note.readOnly = false;
          grid?.lock(false);
          if (scoreField) scoreField.readOnly = false;
        }
        draft.clear();
        editor = null;
        if (job.state !== "submitted") {
          await load();
          await go(job.id);
          return msg("Zurückgegeben.");
        }
        const source = node(job.id)?.source;
        if (!source) return home();
        await load();
        const next = nextPending(taskCopies(source), job.id);
        if (next) return go(next.id);
        await go("");
        msg("Alle Abgaben dieser Aufgabe sind korrigiert.");
      }
    },
  };
  if (job.area !== "student") ans.closest("label").hidden = true;
  restore();
  await turn(0);
  await markSeen(job.id);
}
async function followLink(id) {
  if (!id) throw Error("Nicht freigegeben.");
  const { course: target } = await api("find", { id });
  if (!(await settle())) return;
  await load(target);
  await go(id);
}
// Saves what is open before another place appears.
async function settle() {
  if (editor?.saving()) throw Error("Bitte Speicherung abwarten.");
  // Without a connection it stays in this browser and goes out later.
  await editor?.note?.flush();
  if (dirty && editor) {
    try {
      await editor.save();
    } catch (e) {
      msg(e.message);
    }
  }
  return leave();
}
document.onsubmit = (e) => {
  const f = e.target,
    op = f.dataset.form;
  if (!op) return;
  e.preventDefault();
  const d = Object.fromEntries(new FormData(f));
  run(async () => {
    if (["login", "password"].includes(op)) return start(await api(op, d));
    if (op === "createUser" || op === "reset") {
      await api(op, { ...d, user: f.dataset.id });
      await accounts();
      msg("Konto gespeichert. Startpasswort persönlich weitergeben.");
      return;
    }
    if (op === "createCourse") {
      const { id } = await api(op, d);
      await load(id);
      return go("");
    }
    if (op === "standards") {
      await api(op, { course: cid, titles: d.titles.split("\n").map((t) => t.trim()).filter(Boolean) });
      await home();
      msg("Standardabschnitte gespeichert.");
      return;
    }
    if (op === "newPage") d.title = d.title.trim() || today();
    const at = { ...inside(cur), course: cid, title: d.title };
    const { id } =
      op === "newPage"
        ? await api("createNode", { ...at, kind: "page", pages: staff ? await readFile(d) : undefined })
        : await api("createNode", { ...at, kind: d.kind });
    toggle(cur, true);
    await load();
    await go(id);
  });
};
document.onchange = (e) => {
  const { place } = e.target.dataset;
  if (place) {
    const select = e.target, value = select.value;
    return run(async () => {
      if (!(await settle())) {
        select.value = [...select.options].find((o) => o.defaultSelected)?.value ?? "";
        return;
      }
      if (place === "course") await load(value);
      await go(place === "course" ? "" : value);
      const target = $(`[data-place="${place}"]`);
      if (target) {
        target.closest("details").open = true;
        target.focus();
      }
    });
  }
  if (e.target.id !== "groupFilter") return;
  groupFilter = e.target.value;
  e.target.closest(".status").outerHTML = statusHTML(cur);
};
document.onclick = (e) => {
  const b = e.target.closest("[data-do]");
  if (!b) return;
  const { do: a, id } = b.dataset;
  if (a === "firstCourse") {
    $(".sidebar").open = true;
    return $('[data-form=createCourse] input').focus();
  }
  if (a === "foldAll" || a === "unfoldAll") {
    const roots = ["library", ...(staff ? ["prep", ...pupils().map((m) => "book:" + m.id)] : ["book:" + user.id])];
    for (const key of roots) for (const k of [key, ...below(key).filter((n) => n.kind !== "page").map((n) => n.id)]) a === "foldAll" ? open.delete(k) : open.add(k);
    toggle("library", open.has("library"));
    drawTree();
    return $(`[data-do=${a}]`)?.focus();
  }
  if (a === "fold") {
    toggle(id);
    return drawTree();
  }
  if (["snippet", "unsnippet", "keep"].includes(a)) return snippetAction(a, Number(id));
  run(async () => {
    if (a === "copy") {
      await navigator.clipboard.writeText(address(id));
      return msg("Link kopiert.");
    }
    const tool = editor && b.closest("#view") && !b.closest(".crumbs, .pageActions, .status, .peers, .reviewQueue");
    if (tool) return editor.action(a);
    if (!(await settle())) return;
    if (a === "logout") {
      if (staff && hasFeedback(user.id) && !confirm("Abmelden? Private Rückmeldungsentwürfe in diesem Browser werden dabei gelöscht.")) return;
      await api(a);
      // Notebooks the web app keeps in this browser go as well.
      await import("/app/store.js").then((s) => s.forgetOthers(null)).catch(() => {});
      clearFeedback(user.id);
      user = null;
      history.replaceState(null, "", "/");
      return login();
    }
    if (a === "users") {
      Object.assign(seek, { text: "", cls: "" });
      return accounts();
    }
    if (a === "newPupil") return newPupil();
    if (a === "importPupils") return importPupils();
    if (a === "addAll") {
      const list = missing();
      if (list.length > 40 && !confirm(`${list.length} Personen in den Kurs aufnehmen?`)) return;
      for (let i = 0; i < list.length; i += 500)
        await api("member", { course: cid, users: list.slice(i, i + 500).map((u) => u.id), add: true });
      return again();
    }
    if (a === "setClass") {
      const u = users.find((u) => u.id === id);
      const data = await ask("Klasse von " + u.name, classField(u.class), "Speichern");
      if (!data) return;
      await api("setClass", { user: id, class: data.get("class") });
      return again();
    }
    if (a === "password") return password();
    if (a === "home") return home();
    if (a === "go" || a === "peer") return go(id);
    if (a === "taskTable") return saveOverview();
    if (a === "correct") return go(taskCopies(id).find((n) => n.state === "submitted").id);
    if (a === "archiveList") return archiveList();
    if (a === "resetPupil") return resetPupil(users.find((u) => u.id === id));
    if (a === "deleteCourse") {
      const { title } = (await api("courses", { archived: true })).courses.find((c) => c.id === id);
      if (!confirm(`Kurs „${title}“ endgültig löschen?\n\nInhaltsbibliothek, Vorbereitung und alle Schülerhefte mit Abgaben und Korrekturen werden vom Server entfernt.\n\nDas lässt sich nicht rückgängig machen.`)) return;
      await api("deleteCourse", { course: id });
      if (cid === id) await load("");
      await archiveList();
      return msg("Der Kurs ist gelöscht.");
    }
    if (a === "unarchive") {
      await api("archiveCourse", { course: id, archived: false });
      await load(id);
      await go("");
      return msg("Der Kurs ist wieder aktiv.");
    }
    if (a === "archive") {
      if (!confirm("„" + course.course.title + "“ archivieren? Lernende haben dann keinen Zugriff mehr und Codes des Kurses enden. Zurückholen ist jederzeit möglich.")) return;
      await api("archiveCourse", { course: id, archived: true });
      await load("");
      await go("");
      return msg("Archiviert. Du findest den Kurs unter „Archiv“.");
    }
    if (a === "copyCourse") {
      const data = await ask("Für neues Schuljahr kopieren", `<label>Name des neuen Kurses<input name="title" required maxlength="150" value="${esc(course.course.title)}"></label><p class="muted">Übernommen werden Inhaltsbibliothek, Vorbereitung und Standardabschnitte, keine Personen, Gruppen, Schülerhefte, Codes und Fristen.</p>`, "Kopieren");
      if (!data) return;
      const copy = await api("copyCourse", { course: cid, title: data.get("title") });
      await load(copy.id);
      await go("");
      return msg("Kurs kopiert.");
    }
    if (a === "course") {
      await load(id);
      return go("");
    }
    if (a === "disable") {
      await api(a, { user: id, disabled: !users.find((u) => u.id === id).disabled });
      return accounts();
    }
    if (a === "deleteUser") {
      const u = users.find((u) => u.id === id);
      const rest = u.role === "teacher"
        ? "Die Kurse samt den Arbeiten der Lernenden bleiben und gehen an dich über."
        : "Auch die Kurshefte und Abgaben dieser Person werden gelöscht.";
      if (!confirm(`Konto „${u.name}“ (${u.login}) endgültig löschen?\n\nAlle privaten Hefte und Medien dieser Person auf dem Server werden entfernt. ${rest}\n\nDas lässt sich nicht rückgängig machen.`)) return;
      await api(a, { user: id });
      await accounts();
      return msg("Konto gelöscht.");
    }
    if (a === "reset") {
      const r = $("#reset");
      r.innerHTML =
        "<h3>" + esc(users.find((u) => u.id === id).name) + "</h3>" +
        form(a, field("password", "Startpasswort (12+)", "password"), "Zurücksetzen");
      r.querySelector("form").dataset.id = id;
      r.querySelector("input").focus();
      return;
    }
    if (a === "chooseReady") {
      for (const x of $(`[data-task="${id}"]`).querySelectorAll("[name=chosen]")) x.checked = returnable(node(x.value));
      return;
    }
    if (a === "bulkReturned" || a === "bulkReviewed") return bulk(id, a === "bulkReturned" ? "returned" : "reviewed");
    const n = node(id);
    if (a === "move") return moveTo(n);
    if (a === "distribute") return distribute(n);
    if (a === "code") return showCode(n);
    const kept = [...main.querySelectorAll("details[data-key][open]")].map((x) => x.dataset.key);
    if (a === "rename") {
      const data = await ask("Umbenennen", `<label>Name<input name="title" required maxlength="180" value="${esc(n.title)}"></label>`, "Speichern");
      if (!data) return;
      await api("renameNode", { id, title: data.get("title") });
    }
    if (a === "remove") {
      if (!confirm("„" + n.title + "“ mit allen Inhalten in den Kurspapierkorb legen?" + (staff ? "" : " Nur Lehrkräfte können es zurückholen."))) return;
      await api("deleteNode", { id });
      cur = placeOf(n);
    }
    if (a === "restore") await api("restoreNode", { id });
    if (a === "due" && !(await changeDue(id))) return;
    if (a === "maximum" && !(await changeMaximum(n))) return;
    if (a === "rubric" && !(await editRubric({ api, ask, esc, id }))) return;
    if (a === "renameCourse") {
      const data = await ask("Kurs umbenennen", `<label>Name<input name="title" required maxlength="150" value="${esc(course.course.title)}"></label>`, "Speichern");
      if (!data) return;
      await api(a, { course: cid, title: data.get("title") });
    }
    if (a === "addTeacher") await addTeacher();
    if (a === "dropTeacher") {
      if (!confirm("Lehrkraft aus dem Kurs herausnehmen?")) return;
      await api("coTeacher", { course: cid, user: id, add: false });
    }
    if (a === "group") await editGroup(course.groups.find((g) => g.id === id));
    if (a === "ungroup") {
      if (!confirm("Gruppe löschen? Hefte und Arbeiten bleiben erhalten.")) return;
      await api("deleteGroup", { id });
    }
    if (a === "member") {
      await api(a, { course: cid, user: id, add: !course.members.some((m) => m.id === id) });
      return again();
    }
    await home();
    for (const key of kept) main.querySelector(`[data-key="${key}"]`)?.setAttribute("open", "");
  });
};
window.addEventListener("online", () => {
  editor?.retry();
  editor?.note?.flush();
  if (staff) sendDrafts(user.id, editor?.id, (d) => api("draftFeedback", d));
});
window.addEventListener("pagehide", () => editor?.backup());
document.addEventListener("visibilitychange", () => { if (document.hidden) editor?.backup(); });
document.addEventListener("keydown", (e) => {
  if (!editor || locked || e.isComposing || e.altKey || $("dialog")) return;
  const mod = e.metaKey || e.ctrlKey, key = e.key.toLowerCase();
  const typing = e.target.closest("input,textarea,select,[contenteditable=true]");
  if (mod && key === "s" && $("#rub")) {
    e.preventDefault();
    if (!e.repeat && dirty) run(() => editor.save());
    return;
  }
  const action = mod && key === "enter" && !e.shiftKey ? "reviewed" :
    typing ? null : mod ? (key === "z" && !e.shiftKey ? "undo" : null) :
    ({ b: "pen", t: "text", e: "erase" })[key];
  let button = action && $(`#view [data-do="${action}"]`);
  if (!typing && mod && e.shiftKey && ["ArrowLeft","ArrowRight"].includes(e.key))
    button = document.querySelectorAll(".peers button")[Number(e.key === "ArrowRight")];
  if (!button || button.hidden || button.disabled) return;
  e.preventDefault();
  if (!e.repeat) button.click();
});
window.onpopstate = () => {
  if (user && !user.reset) run(async () => ((await settle()) ? follow() : null));
};
run(async () => {
  let v;
  try {
    v = await api("me");
  } catch {
    return login();
  }
  await start(v);
});

// Follows changes of others. Never replaces forms, drawings or a pending submission.
let checking = false;
setInterval(async () => {
  if (checking || locked || dirty || editor?.note?.pending() || document.hidden || !user || !cid || !course || !$("#view")) return;
  const before = course, current = editor, stamp = current?.stamp();
  const idle = () => !locked && !dirty && !editor?.note?.pending() && before === course && current === editor;
  checking = true;
  try {
    const next = await api("course", { course: cid });
    if (!idle() || JSON.stringify(next) === JSON.stringify(before)) return;
    const typing = main.querySelector("#view details[open], #view :is(input, textarea, select):focus");
    course = next;
    if (!$("aside").contains(document.activeElement)) drawTree();
    if (!current) {
      if (!typing) await run(show);
      return;
    }
    const n = node(current.id);
    if (!n) {
      await run(home);
      return msg("Diese Seite ist nicht mehr verfügbar.");
    }
    if ([n.rev, n.correction ?? 0, n.state, n.feedbackID ?? 0].join() === stamp) return;
    if (current.readOnly && !typing) await run(show);
    else msg(n.rev === Number(stamp.split(",")[0]) && !staff ? "Es gibt eine neue Rückmeldung zu dieser Seite. Zum Anzeigen neu öffnen." : "Es gibt einen neueren Stand dieser Seite. Zum Anzeigen neu öffnen.");
  } catch (e) {
    if (idle()) msg("Synchronisierung pausiert · " + e.message);
  } finally {
    checking = false;
  }
}, 12000);
