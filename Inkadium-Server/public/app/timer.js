// Countdowns: the quick one and named ones for experiments. While one runs only its end counts.
import { $, btn, h, menu, say, sheet } from "./dom.js";

const key = "inkadium-timer";
const fresh = (id, name, duration) => ({ id, name, duration, left: duration, end: 0, rang: false });
const quickOne = () => fresh("0", "Timer", 300);

// MARK: The list, without any interface

export const remaining = (t, now) => (t.rang ? 0 : t.end ? Math.max(0, Math.ceil((t.end - now) / 1000)) : t.left);
export const clock = (s) => `${String(Math.floor(s / 60)).padStart(2, "0")}:${String(s % 60).padStart(2, "0")}`;
export const running = (list) => list.filter((t) => t.end && !t.rang).sort((a, b) => a.end - b.end);
export const start = (t, now) => Object.assign(t, { end: now + (t.rang || t.left <= 0 ? t.duration : t.left) * 1000, rang: false });
export const pause = (t, now) => Object.assign(t, { left: remaining(t, now), end: 0 });
export const set = (t, seconds = t.duration) => Object.assign(t, fresh(t.id, t.name, Math.max(1, seconds)));
export function add(list, seconds, count = 1) {
  for (let i = 0, n = 1; i < count; i++) {
    while (list.some((t) => t.name === "Gruppe " + n)) n++;
    list.push(fresh(`${Date.now()}-${n}`, "Gruppe " + n, Math.max(1, seconds)));
  }
  return list;
}
// Marks what ran out, also while the page was away. True once per timer.
export function expire(list, now) {
  const done = running(list).filter((t) => t.end <= now);
  done.forEach((t) => (t.rang = true));
  return done.length > 0;
}
// Signals that ran out and were not heard yet, each as timer and end.
export const due = (list, heard) => list.filter((t) => t.rang).map((t) => t.id + ":" + t.end).filter((k) => !heard.includes(k));
export function load(text) {
  try {
    const list = JSON.parse(text);
    if (Array.isArray(list) && list[0]?.id === "0") return list;
  } catch {}
  return [quickOne()];
}

// MARK: Interface

let list = [quickOne()], ticking, audio, panel;
// Browsers allow sound only after an action of the user, so starting and the first touch after a reload prepare it.
function unlock() {
  try {
    (audio ??= new AudioContext()).resume().then(tick, () => {});
  } catch {}
}
function chime() {
  for (const [i, f] of [880, 880, 1175].entries()) {
    const o = audio.createOscillator(), v = audio.createGain(), at = audio.currentTime + i * 0.28;
    o.frequency.value = f;
    v.gain.setValueAtTime(0.25, at);
    v.gain.exponentialRampToValueAtTime(0.001, at + 0.25);
    o.connect(v).connect(audio.destination);
    o.start(at);
    o.stop(at + 0.26);
  }
}
// What was heard is shared by all tabs and kept apart from the list, which every tab writes.
const heardKey = key + "-gehoert";
const heard = () => {
  try { return JSON.parse(localStorage.getItem(heardKey)) ?? []; } catch { return []; }
};
// A missed signal stays due until a tab could really play it. The lock lets only one tab ring.
function signal() {
  if (audio?.state !== "running" || !due(list, heard()).length) return;
  const play = () => {
    const done = heard(), open = due(list, done);
    if (!open.length) return;
    chime();
    try { localStorage.setItem(heardKey, JSON.stringify([...done, ...open].slice(-50))); } catch {}
    return new Promise((ok) => setTimeout(ok, 900));
  };
  if (navigator.locks) navigator.locks.request(key, play);
  else play();
}
function save() {
  try { localStorage.setItem(key, JSON.stringify(list)); } catch {}
}
function changed() {
  save();
  build();
  tick();
}
// Runs while something counts. It only writes the texts that show a time.
function tick() {
  const now = Date.now();
  if (expire(list, now)) {
    save();
    build();
  }
  signal();
  const going = running(list), ringing = list.filter((t) => t.rang), shown = ringing[0] ?? going[0], box = $(".timer");
  box.hidden = !shown;
  if (shown) {
    const time = clock(remaining(shown, now)), quick = shown === list[0] && ringing.length < 2;
    let text = quick ? time : (ringing.length ? ringing.map((t) => t.name).join(", ") : shown.name) + " " + time;
    if (!ringing.length && going.length > 1) text += " · " + going.length;
    const [close, label] = box.children;
    if (label.textContent !== text) label.textContent = text;
    label.setAttribute("aria-label", "Timer " + text + (ringing.length ? ", abgelaufen" : ""));
    // Only the quick timer or one that has run out can be ended by a single click.
    close.hidden = !ringing.length && shown !== list[0];
    box.classList.toggle("over", ringing.length > 0);
  }
  for (const t of list) {
    const out = panel?.querySelector(`[data-time="${t.id}"]`);
    if (out) out.textContent = clock(remaining(t, now));
  }
  if (going.length && !ticking) ticking = setInterval(tick, 250);
  if (!going.length && ticking) ticking = clearInterval(ticking);
}
const touch = { style: { minHeight: "44px" } };
// A row is built once and then only updated: a field or button in use must not be replaced.
function row(id) {
  const now = () => list.find((t) => t.id === id), act = (run) => say("", { ...touch, onclick: () => (run(now()), changed()) });
  const name = id === "0" ? h("b", { style: { flex: "1" } }, "Einfacher Timer") : h("input", {
    maxLength: 60, "aria-label": "Name des Timers", style: { flex: "1", width: "auto", minWidth: "7em" },
    oninput: (e) => e.target.value.trim() && ((now().name = e.target.value.trim()), save(), build(), tick()),
    onchange: (e) => (e.target.value = now().name),
  });
  const time = h("b", { "data-time": id, style: { fontVariantNumeric: "tabular-nums" } });
  const go = act((t) => (t.end && !t.rang ? pause(t, Date.now()) : (unlock(), start(t, Date.now())))), back = act((t) => set(t));
  back.textContent = "Zurück";
  const trash = id !== "0" && btn("trash", "Löschen", () => ((list = list.filter((t) => t.id !== id)), changed()), touch);
  const line = h("div", { class: "row", "data-id": id }, name, time, go, back, trash);
  line.update = (t) => {
    const going = t.end && !t.rang;
    if (id !== "0" && name !== document.activeElement) name.value = t.name;
    time.textContent = clock(remaining(t, Date.now()));
    time.style.color = t.rang ? "var(--danger)" : "";
    if (go.textContent !== (going ? "Anhalten" : "Start")) go.textContent = going ? "Anhalten" : "Start";
    go.setAttribute("aria-label", t.name + (going ? " anhalten" : " starten"));
    back.setAttribute("aria-label", t.name + " zurücksetzen");
    if (trash) trash.title = t.name + " löschen", trash.setAttribute("aria-label", t.name + " löschen");
  };
  return line;
}
function build() {
  const box = panel?.querySelector(".timers");
  if (!box) return;
  const rows = new Map([...box.children].map((e) => [e.dataset.id, e]));
  for (const t of list) {
    (rows.get(t.id) ?? box.appendChild(row(t.id))).update(t);
    rows.delete(t.id);
  }
  rows.forEach((e) => e.remove());
}
function open() {
  const field = (value, label, max) => h("input", { type: "number", value, min: 0, max, "aria-label": label });
  const minutes = field(5, "Minuten", 999), seconds = field(0, "Sekunden", 999), count = field(4, "Anzahl Gruppen", 12);
  const create = (n) => {
    const length = Math.round((+minutes.value || 0) * 60 + (+seconds.value || 0));
    if (length > 0) add(list, length, Math.max(1, Math.min(12, Math.round(n) || 1))), changed();
  };
  panel = sheet("Versuchstimer", [
    h("div", { class: "timers", style: { display: "flex", flexDirection: "column", gap: "8px" } }),
    h("hr"),
    h("div", { class: "row" }, "Dauer", minutes, "min", seconds, "s", say("Timer hinzufügen", { ...touch, onclick: () => create(1) })),
    h("div", { class: "row" }, count, "Gruppen", say("Für alle Gruppen anlegen", { ...touch, onclick: () => create(+count.value) })),
  ], { cls: "wide", onclose: () => (panel = null) });
  build();
}
export const timerMenu = (a) => menu(a, ["Timer",
  ...[1, 3, 5, 10, 15].map((m) => [m === 1 ? "1 Minute" : m + " Minuten", () => (unlock(), set(list[0], m * 60), start(list[0], Date.now()), changed())]),
  (list[0].end > 0) && ["Timer beenden", () => (set(list[0], 300), changed())],
  "-", ["Versuchstimer …", open]]);
export function timerInit() {
  list = load(localStorage.getItem(key));
  $(".timer").append(
    btn("close", "Timer beenden", () => {
      const t = list.find((x) => x.rang) ?? list[0];
      set(t);
      changed();
    }),
    h("button", { type: "button", class: "time", style: { background: "none", border: "0", minHeight: "44px", fontWeight: "700" }, onclick: open }));
  // The first action after a reload allows the sound again. Touch counts when the finger lifts.
  const wake = () => audio?.state !== "running" && list.some((t) => t.end) && unlock();
  for (const e of ["pointerup", "keydown"]) addEventListener(e, wake, true);
  addEventListener("storage", (e) => e.key === key && ((list = load(e.newValue)), build(), tick()));
  tick();
}
