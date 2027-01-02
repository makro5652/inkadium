// Paper of new and open pages, and the edges of endless paper. No drawing and no storage here.
import { a4, hull, paperBox, setPaper, shifted, sizes, union, visible } from "./geo.js";

export const formats = { "A4 Hoch": "A4 Hochformat", "A4 Quer": "A4 Querformat", Endlos: "Endlos" };
// Until 1.10 "Endlos" was the preset, so it says nothing about what somebody wants. A4 Quer was chosen.
export const newPaper = ({ paperV, paper, sheets } = {}) => ({
  paperV: 2,
  paper: paperV === 2 ? (formats[paper] ? paper : "A4 Hoch") : paper === "A4 Quer" ? paper : "A4 Hoch",
  sheets: Math.min(10, Math.max(1, Math.round(sheets) || 1)),
});

// The page in another format, with everything on it still on the sheets. Null where that is not possible.
export function convert(page, paper) {
  if (paper === "Endlos" || sizes[page.paper]) return setPaper(page, paper);
  const [width, height] = sizes[paper];
  // The headings of endless paper are wider than a sheet.
  const items = page.items.map((t) => {
    if (t.role !== "title" && t.role !== "date") return t;
    const w = Math.max(60, Math.min(t.box[1][0], width - 2 * Math.max(0, t.box[0][0])));
    return w < t.box[1][0] ? { ...t, box: [t.box[0], [w, t.box[1][1]]], ...(t.textWidth ? { textWidth: w } : {}) } : t;
  });
  const b = hull(items);
  if (!b) return setPaper({ ...page, items }, paper);
  const [x, y, w, h] = b;
  if (w > width + 1 || h > height * 100) return null;
  // What lies above or beside the sheet moves onto it, everything together.
  const dx = x < 0 ? -x : x + w > width ? width - x - w : 0, dy = y < 0 ? -y : 0;
  return setPaper({ ...page, items: dx || dy ? items.map((t) => shifted(t, dx, dy)) : items }, paper);
}
// The format a page gets when endless paper is switched off.
export function sheetsFor(page, preset) {
  const b = hull(page.items.filter((t) => t.role !== "title" && t.role !== "date"));
  const wide = b && b[0] + b[2] - Math.min(0, b[0]) > a4[0] + 1;
  return wide ? "A4 Quer" : sizes[preset] ? preset : "A4 Hoch";
}

// Walking through all objects while the view moves would cost in every picture.
const extents = new WeakMap();
export function extentOf(page) {
  if (!extents.has(page)) extents.set(page, hull(page.items.filter((t) => visible(page, t) && !t.hidden && t.kind !== "Druckrahmen")));
  return extents.get(page);
}
// The farthest offsets without a second swipe, see PanEdge in Helpers.swift. `size` is the size of the view.
export function panRange(page, z, size) {
  const endless = !paperBox(page), b = extentOf(page);
  const width = endless ? a4[0] : paperBox(page)[2];
  const hi = [Math.max(18, (size[0] - width * z) / 2), 50];
  if (b) [0, 1].forEach((k) => b[k] < 0 && (hi[k] = Math.max(hi[k], 18 - b[k] * z)));
  if (!endless) return { lo: [-Infinity, -Infinity], hi };
  // Endless paper holds on all sides: at an A4 sheet in the corner together with what is written.
  const all = union([[0, 0, ...a4], ...(b ? [b] : [])]);
  return { lo: [0, 1].map((k) => Math.min(hi[k], size[k] - 18 - (all[k] + all[k + 2]) * z)), hi };
}

// Holds the view at an edge. A second pull the same way within a second opens it.
export class Edge {
  open = [[false, false], [false, false]]; // For each axis: towards smaller and towards larger offsets.
  armed = [[-1e9, -1e9], [-1e9, -1e9]];
  pull = [0, 0];
  begin(at, { lo, hi }, now) {
    this.open = [0, 1].map((k) => [at[k] < lo[k] - 1 || now - this.armed[k][0] < 1000, at[k] > hi[k] + 1 || now - this.armed[k][1] < 1000]);
    this.pull = [0, 0];
  }
  move(k, old, d, { lo, hi }) {
    const to = old + d, [low, high] = this.open[k];
    if (d > 0 && !high && to > hi[k]) return (this.pull[k] += d), Math.max(old, hi[k]);
    if (d < 0 && !low && to < lo[k]) return (this.pull[k] += d), Math.min(old, lo[k]);
    return to;
  }
  end(now) {
    this.pull.forEach((d, k) => {
      if (Math.abs(d) > 20 && Math.abs(d) * 2 > Math.abs(this.pull[1 - k])) this.armed[k][d > 0 ? 1 : 0] = now;
    });
  }
  clamp(k, v, { lo, hi }) {
    const [low, high] = this.open[k];
    if (!high) v = Math.min(v, hi[k]);
    return low ? v : Math.max(v, lo[k]);
  }
}
