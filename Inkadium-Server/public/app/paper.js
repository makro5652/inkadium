// Paper of new and open pages, and the edges of endless paper. No drawing and no storage here.
import { a4, dateBelow, hull, paperBox, setPaper, shifted, sizes, touches, union, visible } from "./geo.js";
import { bounds, sheetCount } from "./format.js";

export const formats = { "A4 Hoch": "A4 Hochformat", "A4 Quer": "A4 Querformat", Endlos: "Endlos" };
// Until 1.10 "Endlos" was the preset, so it says nothing about what somebody wants. A4 Quer was chosen.
export const newPaper = ({ paperV, paper, sheets } = {}) => ({
  paperV: 2,
  paper: paperV === 2 ? (formats[paper] ? paper : "A4 Hoch") : paper === "A4 Quer" ? paper : "A4 Hoch",
  sheets: Math.min(10, Math.max(1, Math.round(sheets) || 1)),
});

// The paper a page had before it became endless, for this session. The number of sheets stays with the page.
const former = new Map();
export const formerPaper = (page) => former.get(page.id);

// What belongs together: grouped or touching objects. A touching chain higher than `limit` counts as
// its groups only, as `pieces` in Import.swift.
function pieces(items, limit) {
  const root = items.map((_, i) => i), groups = new Map();
  const find = (i) => (root[i] === i ? i : (root[i] = find(root[i])));
  const join = (a, b) => (root[find(b)] = find(a));
  items.forEach((t, i) => t.group && (groups.has(t.group) ? join(groups.get(t.group), i) : groups.set(t.group, i)));
  const byGroup = items.map((_, i) => find(i));
  // 3 pt of slack, as in Swift.
  const near = items.map((t) => (([x, y, w, h]) => [x - 3, y - 3, w + 6, h + 6])(bounds(t))), sorted = items.map((_, i) => i).sort((a, b) => near[a][1] - near[b][1]);
  sorted.forEach((a, k) => {
    for (let j = k + 1; j < sorted.length && near[sorted[j]][1] < near[a][1] + near[a][3]; j++)
      if (touches(near[a], near[sorted[j]])) join(a, sorted[j]);
  });
  const piece = (members) => ({ members, box: union(members.map((i) => bounds(items[i]))) });
  return [...Map.groupBy(items.keys(), find).values()].map(piece)
    .flatMap((c) => (c.box[3] <= limit ? [c] : [...Map.groupBy(c.members, (i) => byGroup[i]).values()].map(piece)));
}

// Boxes, from top to bottom, onto sheets of this size. A box keeps its place beside the others where it
// can, moves in from the side and goes below what it would newly cover. Null: one is too large.
function flow(boxes, width, height) {
  const moves = [];
  let sheet = 0, shift = 0, placed = [];
  for (const k of boxes.map((_, i) => i).sort((a, b) => boxes[a][1] - boxes[b][1] || boxes[a][0] - boxes[b][0])) {
    const r = boxes[k], [ox, oy, w, h] = r;
    if (w > width + 0.5 || h > height + 0.5) return null;
    const x = Math.max(0, Math.min(ox, width - w));
    let y = Math.max(0, oy - shift);
    for (;;) {
      if (y + h > height + 0.5) {
        sheet++;
        placed = [];
        y = Math.max(0, Math.min(36, height - h));
        shift = oy - y;
      }
      const now = [x, y, w, h], hit = placed.find((p) => touches(p.now, now) && !touches(p.old, r));
      if (!hit) {
        placed.push({ now, old: r });
        break;
      }
      y = hit.now[1] + hit.now[3] + 4;
    }
    moves[k] = [x - ox, y - oy + sheet * height];
  }
  return { moves, sheets: sheet + 1 };
}

// A locked sheet of a worksheet or PDF.
const printout = (t) => {
  const [, , w, h] = bounds(t), short = Math.min(w, h), ratio = Math.max(w, h) / short;
  return t.locked && (t.kind === "Bild" || t.kind === "PDF") && short > 300 && ratio >= 1.3 && ratio <= 1.5;
};

// The page in another format. Nothing ends up outside the sheets and nothing is made smaller: what does not
// fit where it is moves in or on to a further sheet. Null if that cannot be done. The rules of
// `change(to:)` in NewPages.swift. `reflow` measures a heading anew that has to get narrower.
const narrowed = (t, textWidth) => ({ ...t, textWidth, box: [t.box[0], [textWidth, t.box[1][1]]] });
export function convert(page, paper, reflow = narrowed) {
  if (paper === page.paper) return page;
  if (paper === "Endlos") {
    if (page.id && sizes[page.paper]) former.set(page.id, page.paper);
    const count = sheetCount(page), next = setPaper(page, paper);
    return count > 1 ? { ...next, sheets: count } : next;
  }
  const [width, height] = sizes[paper], column = !sizes[page.paper], old = sizes[page.paper]?.[1] ?? 0;
  const kept = column && Number.isSafeInteger(page.sheets) ? Math.max(1, page.sheets) : 1;
  // A heading may be wider than the new sheet.
  const items = dateBelow(page.items.map((t) => {
    const [x, , w] = t.role === "title" ? bounds(t) : [0, 0, 0];
    return x + w > width + 0.5 ? reflow(t, Math.max(70, width - Math.max(0, t.box[0][0]) - 40)) : t;
  }));
  const content = items.filter((t) => t.kind !== "Druckrahmen"), framed = content.length < items.length;
  const count = column ? 1 : sheetCount(page);
  const index = (y) => Math.min(count - 1, Math.max(0, Math.floor(y / old)));
  const sources = Array.from({ length: count }, () => []);
  for (const unit of pieces(content, Math.min(600, height))) {
    const [x, y, w, h] = unit.box, i = column ? 0 : index(y + h / 2);
    sources[i].push({ members: unit.members, box: [x, y - i * old, w, h] });
  }
  // Out of endless paper, printouts need a sheet each.
  const cut = column && content.some((t) => {
    const [, y, , h] = bounds(t);
    return printout(t) && y + h > (Math.floor(Math.max(0, y) / height) + 1) * height + 0.5;
  });
  const moved = new Map();
  let at = 0; // The first new sheet of each old one. Empty sheets keep theirs.
  for (const [i, units] of sources.entries()) {
    const all = union(units.map((u) => u.box));
    // An endless page may run on over the edges between sheets.
    const fits = ([x, y, w, h]) => x >= -0.5 && y >= -0.5 && x + w <= width + 0.5 && (column || y + h <= height + 0.5);
    let moves = units.map(() => [0, 0]), used = 1, low = all ? all[1] + all[3] : 0;
    if (cut || !units.every((u) => fits(u.box))) {
      // Print frames would stay behind.
      if (framed) return null;
      const dx = Math.max(0, -all[0]), dy = Math.max(0, -all[1]);
      if (column && !cut && all[0] + all[2] + dx <= width + 0.5) {
        moves = units.map(() => [dx, dy]);
        low += dy;
      } else {
        const result = flow(units.map((u) => u.box), width, height);
        if (!result) return null;
        ({ moves, sheets: used } = result);
        low = 0;
      }
    }
    if (column) used = Math.max(used, Math.ceil((low - 0.5) / height));
    const lift = at * height - i * old;
    units.forEach((u, k) => u.members.forEach((m) => moved.set(content[m].id, [moves[k][0], moves[k][1] + lift])));
    // Frames stay on their sheet.
    if (!column)
      for (const f of items) {
        const [, y, , h] = bounds(f);
        if (f.kind === "Druckrahmen" && index(y + h / 2) === i) moved.set(f.id, [0, lift]);
      }
    at += used;
  }
  if (at > 100) return null;
  // A frame and what it shows go the same way, or nothing changes.
  const way = (t) => moved.get(t.id) ?? [0, 0];
  const apart = items.some((f) => f.kind === "Druckrahmen" && items.some((t) => touches(bounds(t), bounds(f)) && Math.hypot(way(t)[0] - way(f)[0], way(t)[1] - way(f)[1]) > 0.5));
  if (apart) return null;
  const sheets = Math.max(at, kept);
  const { sheets: _, ...rest } = page;
  return {
    ...rest, paper, ...(sheets > 1 ? { sheets: Math.min(100, sheets) } : {}),
    items: items.map((t) => {
      const [dx, dy] = moved.get(t.id) ?? [0, 0];
      return dx || dy ? shifted(t, dx, dy) : t;
    }),
  };
}
// The format a page gets when endless paper is switched off: the former one, else that of new pages.
// The other orientation if the content only fits there.
export function sheetsFor(page, preset) {
  const wanted = formerPaper(page) ?? (preset === "A4 Quer" ? preset : "A4 Hoch");
  const order = [wanted, wanted === "A4 Hoch" ? "A4 Quer" : "A4 Hoch"];
  const width = Math.max(0, ...page.items.filter((t) => t.role !== "title" && t.role !== "date").map((t) => bounds(t)[0] + bounds(t)[2]));
  const works = (p) => convert(page, p);
  return order.find((p) => width <= sizes[p][0] + 0.5 && works(p)) ?? order.find(works) ?? wanted;
}

// What is printed, one area for each sheet of output, as printRects in Render.swift: print frames come first.
export function printRects(p) {
  const frames = p.items.filter((t) => t.kind === "Druckrahmen" && visible(p, t) && !t.hidden).map(bounds);
  if (frames.length) return frames;
  if (sizes[p.paper]) return Array.from({ length: sheetCount(p) }, (_, i) => [0, i * sizes[p.paper][1], ...sizes[p.paper]]);
  const b = hull(p.items.filter((t) => visible(p, t) && !t.hidden && t.kind !== "Druckrahmen"));
  return [b ? [b[0] - 18, b[1] - 18, b[2] + 36, b[3] + 36] : [0, 0, ...a4]];
}

// Walking through all objects while the view moves would cost in every picture.
const extents = new WeakMap();
export function extentOf(page) {
  if (!extents.has(page)) extents.set(page, hull(page.items.filter((t) => visible(page, t) && !t.hidden && t.kind !== "Druckrahmen")));
  return extents.get(page);
}
// The farthest offsets without a second swipe, see PanEdge in Helpers.swift. `size` is the size of the view.
export function panRange(page, z, size) {
  // Beside an A4 sheet nothing is seen, so its objects need not be measured.
  const endless = !paperBox(page), b = endless && extentOf(page);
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
