// Windows and side panels that can be made larger and smaller. The size is kept for each window.
// A handle of its own, because CSS `resize` does not work with fingers and pens.
const store = "notizwerk-sizes";
const saved = () => {
  try {
    return JSON.parse(localStorage.getItem(store)) ?? {};
  } catch {
    return {};
  }
};
const keep = (key, value) => {
  try {
    localStorage.setItem(store, JSON.stringify({ ...saved(), [key]: value }));
  } catch {}
};
export const clamp = (v, min, max) => Math.max(Math.min(min, max), Math.min(max, v));
// `x`: 1 where dragging to the right makes it wider, -1 for panels at the right. `both`: also the height.
// `center`: a centred window grows on both sides.
export function resizable(box, key, { grip, x = 1, both = false, center = false, min = [220, 160] } = {}) {
  const own = !grip;
  grip ??= document.createElement("button");
  grip.type = "button";
  grip.classList.add("grip");
  grip.title = "Größe ändern: ziehen oder Pfeiltasten. Doppelklick setzt zurück.";
  grip.setAttribute("aria-label", "Größe ändern");
  const put = (size) => {
    const [w, h] = size ?? [];
    box.style.width = w ? w + "px" : "";
    box.style.flex = w && !both ? "none" : "";
    if (both) box.style.height = h ? h + "px" : "";
    // Never larger than the window, also after it became smaller.
    box.style.maxWidth = w ? "calc(100vw - 10px)" : "";
    box.style.maxHeight = h && both ? "calc(100dvh - 10px)" : "";
  };
  const set = (w, h) => {
    const size = [Math.round(clamp(w, min[0], innerWidth - 10)), both ? Math.round(clamp(h, min[1], innerHeight - 10)) : 0];
    put(size);
    keep(key, size);
  };
  const reset = () => (put(), keep(key, undefined));
  grip.onpointerdown = (e) => {
    e.preventDefault();
    e.stopPropagation();
    grip.setPointerCapture?.(e.pointerId);
    const { width, height } = box.getBoundingClientRect(), f = center ? 2 : 1;
    grip.onpointermove = (m) => {
      const dx = m.clientX - e.clientX, dy = m.clientY - e.clientY;
      // A tap or double click must not fix the size.
      if (Math.hypot(dx, dy) > 3) set(width + dx * x * f, height + dy * f);
    };
    grip.onpointerup = grip.onpointercancel = () => (grip.onpointermove = null);
  };
  grip.ondblclick = reset;
  grip.onkeydown = (e) => {
    const d = { ArrowLeft: [-x, 0], ArrowRight: [x, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key];
    if (e.key === "Delete" || e.key === "Home") return reset();
    if (!d) return;
    e.preventDefault();
    e.stopPropagation();
    const { width, height } = box.getBoundingClientRect();
    set(width + d[0] * 20, height + d[1] * 20);
  };
  put(saved()[key]);
  if (own) box.append(grip);
  return grip;
}
