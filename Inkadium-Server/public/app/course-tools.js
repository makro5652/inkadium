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

// Only the current account and submission can reopen this text. No pupil sees it before review.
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
export function feedbackDraft(user, job, field, status) {
  const key = prefix(user) + job.id + ":" + job.version;
  let pending = false;
  const saved = "Privater Entwurf · lokal gesichert";
  try {
    const value = localStorage.getItem(key);
    if (value !== null) { field.value = value; status.textContent = saved; }
  } catch {}
  field.oninput = () => {
    try {
      localStorage.setItem(key, field.value);
      pending = false;
      status.textContent = saved;
    } catch {
      pending = true;
      status.textContent = "Nicht gesichert · Browserspeicher prüfen";
    }
  };
  return {
    pending: () => pending,
    clear() {
      pending = false;
      try { localStorage.removeItem(key); } catch {}
    },
  };
}
