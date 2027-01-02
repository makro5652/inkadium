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
export function load(text) {
  try {
    const list = JSON.parse(text);
    if (Array.isArray(list) && list[0]?.id === "0") return list;
  } catch {}
  return [quickOne()];
}

// MARK: Interface

let list = [quickOne()], ticking, audio, panel;
// Browsers allow sound only after a click, so every start prepares it.
function unlock() {
  try {
    (audio ??= new AudioContext()).resume();
  } catch {}
}
function chime() {
  if (!audio) return;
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
    chime();
    build();
  }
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
function row(t) {
  const going = t.end && !t.rang, act = (text, label, run) => say(text, { ...touch, "aria-label": t.name + " " + label, onclick: () => (run(), changed()) });
  return h("div", { class: "row" },
    t === list[0] ? h("b", { style: { flex: "1" } }, "Einfacher Timer") : h("input", { value: t.name, maxLength: 60, "aria-label": "Name des Timers", style: { flex: "1", width: "auto", minWidth: "7em" }, onchange: (e) => ((t.name = e.target.value.trim() || t.name), changed()) }),
    h("b", { "data-time": t.id, style: { fontVariantNumeric: "tabular-nums", color: t.rang ? "var(--danger)" : "" } }, clock(remaining(t, Date.now()))),
    going ? act("Anhalten", "anhalten", () => pause(t, Date.now())) : act("Start", "starten", () => (unlock(), start(t, Date.now()))),
    act("Zurück", "zurücksetzen", () => set(t)),
    t !== list[0] && btn("trash", t.name + " löschen", () => ((list = list.filter((x) => x !== t)), changed()), touch));
}
function build() {
  panel?.querySelector(".timers").replaceChildren(...list.map(row));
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
  addEventListener("storage", (e) => e.key === key && ((list = load(e.newValue)), build(), tick()));
  tick();
}
