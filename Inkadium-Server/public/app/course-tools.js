// Course points are fractions of the sheet, but the eraser is round in screen pixels.
export function cut(stroke, x, y, width, height, radius, whole) {
  const points = stroke.points, r2 = radius ** 2, pieces = [];
  let part = [], hit = false;
  const finish = () => {
    if (part.length > 1) pieces.push({ ...stroke, points: part });
    part = [];
  };
  for (let i = 1; i < points.length; i++) {
    const a = points[i - 1], b = points[i];
    const px = (a[0] - x) * width, py = (a[1] - y) * height;
    const dx = (b[0] - a[0]) * width, dy = (b[1] - a[1]) * height;
    const length2 = dx * dx + dy * dy;
    const t = length2 ? -(px * dx + py * dy) / length2 : 0;
    const distance2 = (px + t * dx) ** 2 + (py + t * dy) ** 2;
    const half = length2 ? Math.sqrt(Math.max(0, r2 - distance2) / length2) : 1;
    const lo = Math.max(0, t - half), hi = Math.min(1, t + half);
    if (!part.length) part.push(a);
    if (distance2 >= r2 || hi <= lo) { part.push(b); continue; }
    if (whole) return [];
    hit = true;
    const at = (f) => [a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f];
    if (lo > 0) part.push(at(lo));
    finish();
    if (hi < 1) part = [at(hi), b];
  }
  finish();
  return hit ? pieces : [stroke];
}

export function recipients(dialog, groups) {
  const all = dialog.querySelector("[name=all]");
  const users = [...dialog.querySelectorAll("[name=users]")];
  const sets = new Map([[all, users]]);
  for (const input of dialog.querySelectorAll("[name=groups]")) {
    const group = groups.find((g) => g.id === input.value);
    sets.set(input, users.filter((u) => group.members.includes(u.value)));
  }
  const refresh = () => {
    for (const [input, members] of sets) {
      const count = members.filter((u) => u.checked).length;
      input.disabled = !members.length;
      input.checked = count > 0 && count === members.length;
      input.indeterminate = count > 0 && !input.checked;
    }
    dialog.querySelector("output").textContent = users.filter((u) => u.checked).length + " von " + users.length;
  };
  dialog.addEventListener("change", ({ target }) => {
    if (sets.has(target)) for (const u of sets.get(target)) u.checked = target.checked;
    refresh();
  });
  refresh();
}

// Drafts that are not on the server yet. Only the same account reopens them. No pupil sees them before they are given back.
const prefix = (user) => "inkadium:feedback:" + user + ":";
export function hasFeedback(user) {
  try { return Object.keys(localStorage).some((key) => key.startsWith(prefix(user))); }
  catch { return false; }
}
export function clearFeedback(user) {
  try {
    for (const key of Object.keys(localStorage)) if (key.startsWith(prefix(user))) localStorage.removeItem(key);
  } catch {}
}
const local = (key) => {
  try {
    const v = JSON.parse(localStorage.getItem(key));
    return v && typeof v.text === "string" && typeof v.points === "string" ? v : null;
  } catch { return null; }
};
export const points = (text) => {
  const t = text.trim().replace(",", ".");
  return t === "" ? null : /^\d+(\.\d{1,2})?$/.test(t) ? Number(t) : NaN;
};
export const number = (x) => String(x).replace(".", ",");
const clock = (s) => new Date(s * 1000).toLocaleString("de-DE", { day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" });

// Written here first, then sent. "send" fails with a status if the server answered, without one if it was not reached.
export function feedbackDraft({ user, job, draft, legacy, text, score, grid, status, clash, send, fetch }) {
  const key = prefix(user) + job.id;
  let rev = draft.rev, open = false, unstored = false, conflict = null, confirmed = false, timer, running;
  const values = () => ({ text: text.value, points: score?.value ?? "", ...(grid && { scores: grid.read() }), rev });
  const show = (v) => { text.value = v.text; if (score) score.value = v.points === null ? "" : number(v.points); grid?.show(v.scores); };
  const marked = (list) => list?.some((s) => s.points !== "" && s.points !== null || s.comment);
  const say = (t) => { status.textContent = t; };
  const rest = () => say(draft.updated && (text.value || score?.value || marked(grid?.read())) ? "Entwurf gespeichert · " + clock(draft.updated) : "Für Lernende erst nach dem Zurückgeben sichtbar");
  const drop = () => { try { localStorage.removeItem(key); } catch {} };
  function store() {
    try { localStorage.setItem(key, JSON.stringify(values())); unstored = false; } catch { unstored = true; }
  }
  function collide(other) {
    conflict = other;
    say("Es gibt zwei Fassungen dieses Entwurfs. Bitte eine auswählen.");
    clash.hidden = false;
    clash.querySelector("p").textContent = (other.text || "Ohne Text") + (other.points === null ? "" : " · " + number(other.points) + " Punkte");
  }
  const freeze = (on) => {
    text.readOnly = on;
    if (score) score.readOnly = on;
    grid?.lock(on);
  };
  function input() {
    // Until the teacher chose, the fields are only a part of what is kept on this device.
    if (conflict?.stale) return;
    open = true;
    store();
    say(unstored ? "Nicht gesichert · Browserspeicher prüfen" : "Auf diesem Gerät gesichert …");
    clearTimeout(timer);
    timer = setTimeout(flush, 900);
  }
  // True if the server has what the fields show.
  async function once() {
    const sent = values(), body = payload(sent);
    if (!body) { say("Punkte bitte als Zahl eingeben, zum Beispiel 7 oder 7,5."); return false; }
    try {
      const done = await send({ id: job.id, rev, ...body, ...(confirmed && { confirmed }) });
      confirmed = false;
      rev = done.rev;
      draft.updated = done.updated;
    } catch (e) {
      if (e.status === 409) {
        const other = await fetch().catch(() => null);
        if (other) collide(other);
      } else say(e.status ? e.message : "Offline · Entwurf auf diesem Gerät gesichert");
      return false;
    }
    if (JSON.stringify(values()) !== JSON.stringify({ ...sent, rev: values().rev })) { store(); return once(); }
    open = unstored = false;
    // Another window may have written on meanwhile. Its version stays and asks later.
    const kept = local(key);
    if (kept && JSON.stringify([kept.text, kept.points, kept.scores]) === JSON.stringify([sent.text, sent.points, sent.scores])) drop();
    rest();
    return true;
  }
  async function flush() {
    clearTimeout(timer);
    if (running) return running;
    if (conflict) return false;
    if (!open) return true;
    running = once().finally(() => { running = null; });
    return running;
  }
  // Does the server show the same already?
  const same = (v) => !grid ? points(v.points) === draft.points :
    JSON.stringify(payload(v)?.scores) === JSON.stringify(draft.scores ?? v.scores.map((s) => ({ name: s.name, max: s.max, points: null, comment: "" })));
  show(draft);
  let old;
  try { old = localStorage.getItem(legacy); } catch { old = null; }
  const mine = local(key) ?? (old === null ? null : { text: old, points: "", rev: draft.rev });
  function restore() {
    if (!mine) return rest();
    open = true;
    text.value = mine.text;
    if (score) score.value = mine.points;
    grid?.show(mine.scores ?? draft.scores);
    // Until somebody chose, the old number keeps the server from taking this version.
    rev = mine.rev;
    store();
    if (old !== null && !unstored) localStorage.removeItem(legacy);
    if (mine.rev === draft.rev) timer = setTimeout(flush, 300);
    else if (mine.text === draft.text && same(values())) { rev = draft.rev; open = false; drop(); rest(); }
    else collide(draft);
  }
  // Points of another rubric, of an older server or without parts: nothing is taken over or written before the teacher said so.
  const fits = (list) => {
    const now = grid?.read();
    return !!now && now.length === list.length && now.every((c, i) => c.name === list[i].name && c.max === list[i].max);
  };
  const theirs = draft.scores ? (draft.stale || !fits(draft.scores) ? draft.scores : null) : grid && draft.points !== null ? [] : null;
  const ours = mine?.scores?.some((s) => s.comment || s.points !== "") && !fits(mine.scores) ? mine.scores : null;
  // A total typed here before the rubric existed.
  const total = grid && mine?.points ? mine.points : null;
  const lock = (on) => {
    const title = clash.querySelector("strong");
    if (title) title.textContent = on ? "Bitte prüfen" : "Andere Fassung auf dem Server";
    freeze(on);
    for (const [name, label] of [["theirs", "Andere übernehmen"], ["ours", on ? (grid ? "Ins aktuelle Raster übernehmen" : "Als Gesamtpunkte übernehmen") : "Meine behalten"]]) {
      const button = clash.querySelector(`[data-do=${name}]`);
      if (!button) continue;
      button.textContent = label;
      button.hidden = on && name === "theirs";
    }
  };
  if (theirs || ours || total) {
    conflict = { stale: true };
    if (mine) text.value = mine.text;
    lock(true);
    say("Das Bewertungsraster oder der Entwurf hat sich geändert. Bitte prüfen und bestätigen.");
    const part = (s) => `${s.name}: ${s.points === null || s.points === "" ? "–" : number(s.points)} von ${number(s.max)}${s.comment ? " · " + s.comment : ""}`;
    clash.hidden = false;
    clash.querySelector("p").textContent = "Bisher: " + [
      ...(theirs ? (theirs.length ? theirs.map(part) : ["Gesamtpunkte ohne Aufschlüsselung: " + number(draft.points)]) : []),
      ...(ours ? ["Auf diesem Gerät:", ...ours.map(part)] : []),
      ...(total ? ["Auf diesem Gerät: Gesamtpunkte ohne Aufschlüsselung: " + total] : []),
    ].join(" | ");
  } else restore();
  text.oninput = input;
  if (score) score.oninput = input;
  if (grid) grid.oninput = input;
  return {
    pending: () => open || !!running,
    conflict: () => !!conflict,
    // Locked while the work is given back. An open conflict stays locked afterwards.
    hold: (on) => freeze(on || !!conflict?.stale),
    rev: () => rev,
    flush,
    choose(theirs) {
      if (!conflict) return;
      if (conflict.stale) {
        conflict = null;
        confirmed = true;
        lock(false);
        restore();
        if (!mine) input();
        // The old points stay in sight, to copy them over.
        if (!conflict) for (const button of clash.querySelectorAll("button")) button.hidden = true;
        return;
      }
      rev = conflict.rev;
      draft.updated = conflict.updated;
      if (theirs) { show(conflict); open = false; drop(); }
      conflict = null;
      clash.hidden = true;
      theirs ? rest() : input();
    },
    clear() { clearTimeout(timer); open = unstored = false; drop(); },
  };
}
// Drafts of other pages that were written without a connection. A newer one on the server stays, the page asks then.
export const unsent = (user, id) => !!local(prefix(user) + id);
// What the server gets. Null while something is not a number.
export function payload({ text, points: total, scores }) {
  if (!scores) {
    const value = points(total);
    // Without a rubric on screen, points per criterion that are left over must go.
    return Number.isNaN(value) ? null : { text, points: value, scores: null };
  }
  const list = scores.map((s) => ({ ...s, points: points(String(s.points ?? "")) }));
  return list.some((s) => Number.isNaN(s.points)) ? null : { text, scores: list };
}
export async function sendDrafts(user, except, send) {
  let keys = [];
  try { keys = Object.keys(localStorage).filter((k) => k.startsWith(prefix(user))); } catch {}
  for (const key of keys) {
    const id = key.slice(prefix(user).length), v = local(key), body = v && payload(v);
    if (!body || id === except) continue;
    try {
      await send({ id, rev: v.rev, ...body });
      if (JSON.stringify(local(key)) === JSON.stringify(v)) localStorage.removeItem(key);
    } catch (e) {
      if (!e.status) return;
    }
  }
}
