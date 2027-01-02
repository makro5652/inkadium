// Brush strokes: the same samples, random numbers and grain as Brushes.swift, BrushLibrary.swift, BrushTexture.swift and Drawing.swift.
import { StrokeCurve, color, filtered } from "./format.js";

// 64 bit arithmetic on two halves, BigInt is too slow for thousands of grains.
let hi = 0, lo = 0;
function mul(bh, bl) {
  const al = lo & 0xffff, ah = lo >>> 16, cl = bl & 0xffff, ch = bl >>> 16;
  const low = al * cl, m1 = ah * cl + (low >>> 16), m2 = al * ch + (m1 & 0xffff);
  const top = ah * ch + (m1 >>> 16) + (m2 >>> 16);
  hi = (top + Math.imul(hi, bl) + Math.imul(lo, bh)) >>> 0;
  lo = ((m2 << 16) | (low & 0xffff)) >>> 0;
}
function next() {
  mul(0x5851f42d, 0x4c957f2d);
  const sum = lo + 0xf767814f;
  hi = (hi + 0x14057b7e + (sum > 0xffffffff ? 1 : 0)) >>> 0;
  lo = sum >>> 0;
  return (hi >>> 8) / 16777216;
}
export function seed(index) {
  const n = index + 1;
  hi = Math.floor(n / 4294967296) >>> 0;
  lo = n >>> 0;
  mul(0x9e3779b9, 0x7f4a7c15);
  let l = (lo ^ ((lo >>> 30) | (hi << 2))) >>> 0;
  hi = (hi ^ (hi >>> 30)) >>> 0;
  lo = l;
  mul(0xbf58476d, 0x1ce4e5b9);
  l = (lo ^ ((lo >>> 27) | (hi << 5))) >>> 0;
  hi = (hi ^ (hi >>> 27)) >>> 0;
  lo = l;
  return next;
}
// Smooth random curve, the same for every piece of a stroke.
function drift(x, lane) {
  const i = Math.floor(x), f = x - i, s = f * f * (3 - 2 * f);
  return seed(i * 8191 + lane * 131)() * (1 - s) + seed((i + 1) * 8191 + lane * 131)() * s;
}

// Brush variants: nib "studio.<name>" on top of a known tip, so older apps draw the tip.
// Title, group, tip, width, opacity, spacing, taper.
export const variants = {
  bleistift6b: ["6B-Bleistift", "Skizzieren", "Kohle", 6, 1, 0.17, 0.3],
  buntstift: ["Buntstift", "Skizzieren", "Kreide", 7, 1, 0.17, 0],
  kohleweich: ["Weiche Kohle", "Skizzieren", "Kohle", 32, 1, 0.17, 0],
  roetel: ["Rötel", "Skizzieren", "Kreide", 18, 1, 0.17, 0],
  tuschpinsel: ["Tuschpinsel", "Tuschen", "Tusche", 18, 1, 0.12, 0.8],
  gelstift: ["Gelstift", "Tuschen", "Tusche", 5, 1, 0.17, 0],
  spitzfeder: ["Spitzfeder", "Tuschen", "Bandzug", 13, 1, 0.1, 0.4],
  trockenpinsel: ["Trockenpinsel", "Malen", "Borsten", 30, 1, 0.17, 0],
  gouache: ["Gouache", "Malen", "Borsten", 28, 1, 0.17, 0],
  oel: ["Ölpinsel", "Malen", "Borsten", 30, 1, 0.17, 0],
  aquarellnass: ["Aquarell nass", "Malen", "Lasur", 36, 0.62, 0.15, 0],
  pastell: ["Pastell", "Malen", "Kreide", 24, 1, 0.17, 0],
  schwamm: ["Schwamm", "Malen", "Sprühfarbe", 42, 0.9, 0.48, 0],
  farbspritzer: ["Farbspritzer", "Effekte", "Sprühfarbe", 42, 1, 0.55, 0],
  rauch: ["Rauch", "Effekte", "Airbrush", 46, 0.9, 0.09, 0],
  halbton: ["Rasterpunkte", "Effekte", "Sprühfarbe", 40, 1, 0.17, 0],
  neon: ["Neonröhre", "Effekte", "Licht", 22, 1, 0.17, 0],
  glitzer: ["Glitzer", "Effekte", "Sterne", 30, 1, 0.6, 0],
  kreuzschraffur: ["Kreuzschraffur", "Muster", "Schraffur", 24, 1, 0.3, 0],
  blaetter: ["Blätter", "Muster", "Sterne", 32, 1, 0.16, 0],
  gras: ["Gras", "Muster", "Schraffur", 34, 1, 0.26, 0],
  kontur: ["Konturstift", "Muster", "Doppelspur", 16, 1, 0.17, 0],
};
// Null for unknown names and names on a foreign tip, which then draw the plain tip.
export function variantOf({ nib, tip }) {
  const name = typeof nib === "string" && nib.startsWith("studio.") ? nib.slice(7) : "";
  return Object.hasOwn(variants, name) && variants[name][2] === tip ? name : null;
}
// Random variation from stamp to stamp. Brushes that draw one continuous trace have none.
const among = (own, tips) => (ink) => (variantOf(ink) ? own : tips).includes(variantOf(ink) ?? ink.tip);
const single = among(["schwamm", "farbspritzer", "glitzer", "kreuzschraffur", "gras"], ["Perlen", "Striche", "Kreuze", "Sterne", "Sprühfarbe", "Schraffur"]);
export const stamps = among(["schwamm", "farbspritzer", "glitzer", "kreuzschraffur", "gras", "blaetter", "rauch", "neon"], ["Perlen", "Striche", "Kreuze", "Sterne", "Sprühfarbe", "Schraffur", "Airbrush", "Licht"]);
// Round stamps look the same in every direction.
export const turns = among(["glitzer", "kreuzschraffur", "blaetter", "gras"], ["Striche", "Sterne", "Kreuze", "Schraffur"]);
export const textured = among(["bleistift6b", "buntstift", "kohleweich", "roetel", "trockenpinsel", "aquarellnass", "pastell", "schwamm", "rauch", "halbton"], ["Borsten", "Lasur", "Sprühfarbe", "Kreide", "Kohle"]);
// A stamp with its own variation. The order of the random numbers is part of the format.
const shades = 5;
function jittered(s, ink) {
  const random = seed(s.index * 7919 + 524287), across = random() * 2 - 1, along = random() * 2 - 1, size = random(), turn = random() * 2 - 1;
  const q = { ...s, shade: Math.min(shades - 1, Math.floor(random() * shades)) };
  if (ink.scatter != null) {
    const x = along * 0.35 * ink.scatter * s.radius, y = across * 1.2 * ink.scatter * s.radius;
    q.x += x * Math.cos(s.angle) - y * Math.sin(s.angle);
    q.y += x * Math.sin(s.angle) + y * Math.cos(s.angle);
  }
  if (ink.sizeJitter != null) q.radius *= 1 - 0.8 * size * ink.sizeJitter;
  if (ink.angleJitter != null && turns(ink)) q.angle += turn * Math.PI * ink.angleJitter;
  return q;
}
// Colours from 0 to 1. Shade 2 is the plain colour. Grey has no hue, so the brightness changes as well.
function shaded(c, shade, amount) {
  if (shade === 2 || !(amount > 0)) return c;
  const high = Math.max(...c), range = high - Math.min(...c), [r, g, b] = c;
  const value = clamp(high + [0.12, -0.24, 0, 0.24, -0.12][shade] * amount), strength = high > 0 ? range / high : 0;
  const hue = (range > 0 ? (high === r ? (g - b) / range : high === g ? (b - r) / range + 2 : (r - g) / range + 4) : 0) + ((shade - 2) / 2) * amount * 0.25 * 6;
  return [5, 3, 1].map((n) => {
    const k = (((n + hue) % 6) + 6) % 6;
    return value - value * strength * Math.max(0, Math.min(k, 4 - k, 1));
  });
}
// Towards white (positive) or black (negative).
const toned = (c, tone) => c.map((x) => (tone < 0 ? x * (1 + tone) : x + (1 - x) * tone));

// A virtual slanted nib keeps direction-sensitive strokes available with a mouse.
export function strokeWidths(t, pts) {
  if (t.kind !== "Stift" || pts.length < 2) return null;
  const { nib, width } = t.ink, pressure = t.tiltWidths?.length === pts.length ? t.tiltWidths : null;
  if (nib !== "fountain" && nib !== "brush") return pressure;
  const way = [0];
  for (let i = 1; i < pts.length; i++) way.push(way[i - 1] + Math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]));
  const end = way.at(-1), taper = Math.max(0.001, Math.min(end * 0.35, width * 2.5));
  const raw = pts.map((_, i) => {
    const p = pts[Math.max(0, i - 1)], q = pts[Math.min(pts.length - 1, i + 1)], a = Math.atan2(q[1] - p[1], q[0] - p[0]);
    return nib === "fountain" ? 0.5 + 0.78 * Math.abs(Math.sin(a - 0.42)) : 0.65 + 0.66 * Math.abs(Math.sin(a));
  });
  return pts.map((_, i) => {
    // Mouse positions are whole pixels. Without an average the width would flicker.
    const near = raw.slice(Math.max(0, i - 3), i + 4);
    const factor = ((pressure?.[i] ?? 1) * near.reduce((a, b) => a + b, 0)) / near.length;
    if (nib === "fountain") return factor;
    return factor * (0.2 + 0.8 * Math.sin((Math.min(1, Math.min(way[i], end - way[i]) / taper) * Math.PI) / 2));
  });
}
// Everything that is more than a line of constant width.
export const isBrush = (t) =>
  t.kind === "Stift" && (t.ink.tip != null || ["pencil", "fountain", "brush"].includes(t.ink.nib) || (t.tiltWidths != null && t.tiltWidths.length === t.points.length));

// Points of a pen along its curve, close enough together to look round.
function penSamples(t) {
  const pts = filtered(t);
  if (!pts.length) return [];
  const widths = strokeWidths(t, pts), radius = (i) => (t.ink.width / 2) * (widths?.[i] ?? 1);
  const out = [{ x: pts[0][0], y: pts[0][1], angle: 0, radius: radius(0), distance: 0, index: 0 }], curve = new StrokeCurve(pts);
  for (let i = 1; i < pts.length; i++) {
    if (pts[i][0] === pts[i - 1][0] && pts[i][1] === pts[i - 1][1]) continue;
    const n = curve.pieces(i);
    for (let k = 1; k <= n; k++) {
      const f = k / n, [x, y, angle] = curve.at(i, f);
      out.push({ x, y, angle, radius: radius(i - 1) * (1 - f) + radius(i) * f, distance: 0, index: out.length });
    }
  }
  return out;
}
// Sampled by distance, independent of the event rate.
export function brushSamples(t) {
  const pts = filtered(t), { ink } = t;
  if (!pts.length) return [];
  const w = Math.max(0.001, ink.width), step = Math.max(w * Math.max(0.05, ink.spacing ?? 0.17), 0.24), way = [0];
  for (let i = 1; i < pts.length; i++) way.push(way[i - 1] + Math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]));
  const length = way.at(-1);
  if (!Number.isFinite(length)) return [];
  if (length < 0.00001) return [{ x: pts[0][0], y: pts[0][1], angle: 0, radius: w * 0.5, distance: 0, index: 0 }];
  // Pieces of an erased stroke keep sampling on the grid of the original stroke.
  const offset = t.strokeStart ?? 0, total = Math.max(t.strokeLength ?? 0, offset + length), interval = Math.max(step, total / 4096);
  const epsilon = interval * 0.0001, stops = [], discrete = single(ink);
  if (discrete) {
    for (let n = Math.ceil((offset - epsilon) / interval); n * interval <= offset + length + epsilon; n++) stops.push([Math.min(length, Math.max(0, n * interval - offset)), n]);
  } else {
    let n = Math.floor((offset + epsilon) / interval);
    stops.push([0, n++]);
    for (; n * interval < offset + length - epsilon; n++) stops.push([n * interval - offset, n]);
    stops.push([length, n]);
  }
  const pressure = t.tiltWidths?.length === pts.length ? t.tiltWidths : null, taperLength = Math.max(0.001, Math.min(total * 0.36, w * 3));
  const curve = new StrokeCurve(pts);
  let i = 1;
  return stops.map(([d, index]) => {
    while (i + 1 < pts.length && (way[i] < d || way[i] === way[i - 1])) i++;
    const f = Math.min(1, Math.max(0, (d - way[i - 1]) / Math.max(0.000001, way[i] - way[i - 1])));
    const [x, y, angle] = curve.at(i, f), force = (pressure?.[i - 1] ?? 1) * (1 - f) + (pressure?.[i] ?? 1) * f, distance = offset + d;
    const edge = Math.min(1, Math.max(0, Math.min(distance, total - distance)) / taperLength), taper = 1 - (1 - edge) * (ink.taper ?? 0);
    return { x, y, angle, radius: w * 0.5 * Math.max(0.05, Math.min(1.5 * (1 + 3 * (ink.tilt ?? 0)), force)) * Math.max(0.05, taper), distance, index,
      edge: !discrete && Math.abs(index * interval - distance) > epsilon * 2 }; // First or last point of a piece, off the regular grid.
  });
}

// Paper grain and soft dabs, computed once and shared by all strokes.
const side = 256, images = new Map();
function field(octaves, low) {
  hi = 0;
  lo = low;
  const sum = new Float64Array(side * side);
  for (const [cells, weight] of octaves) {
    const grid = Float64Array.from({ length: cells * cells }, next), f = cells / side;
    for (let y = 0, at = 0; y < side; y++)
      for (let x = 0; x < side; x++) {
        const i = Math.floor(x * f), j = Math.floor(y * f), a = x * f - i, b = y * f - j;
        const s = a * a * (3 - 2 * a), t = b * b * (3 - 2 * b), k = (i + 1) % cells, l = (j + 1) % cells;
        const top = grid[j * cells + i] * (1 - s) + grid[j * cells + k] * s, under = grid[l * cells + i] * (1 - s) + grid[l * cells + k] * s;
        sum[at++] += weight * (top * (1 - t) + under * t);
      }
  }
  // Even distribution: a threshold of 0.4 covers exactly 40 percent of the area.
  const out = new Float32Array(sum.length);
  Uint32Array.from(sum.keys()).sort((a, b) => sum[a] - sum[b]).forEach((i, rank) => (out[i] = rank / sum.length));
  return out;
}
let tooth, lumps, cloud;
function image(key, size, [r, g, b], alpha) {
  let found = images.get(key);
  if (found) return found;
  if (images.size > 400) images.clear();
  found = new OffscreenCanvas(size, size);
  const c = found.getContext("2d"), data = c.createImageData(size, size);
  for (let y = 0, i = 0; y < size; y++)
    for (let x = 0; x < size; x++, i += 4) data.data.set([r, g, b, Math.floor(Math.min(1, Math.max(0, alpha(x, y))) * 255)], i);
  c.putImageData(data, 0, 0);
  images.set(key, found);
  return found;
}
// Finer grain than pixels has to be averaged, a pattern would only pick single grains.
function reduced(key, image, size) {
  let found = images.get(key + "/" + size);
  if (found) return found;
  found = new OffscreenCanvas(size, size);
  const c = found.getContext("2d");
  c.imageSmoothingQuality = "high";
  c.drawImage(image, 0, 0, size, size);
  images.set(key + "/" + size, found);
  return found;
}
const clamp = (v) => Math.min(1, Math.max(0, v));
// Paper that takes colour on the given share of its surface, with its name. The screen is made of round
// dots in diagonal rows that merge as the coverage grows.
function paper(coverage, kind) {
  const step = Math.round(clamp(coverage) * 40), share = step / 40, level = share * 1.16 - 0.08;
  if (kind === "rough") {
    lumps ??= field([[256, 0.45], [128, 0.25], [40, 0.3]], 23);
    return ["r" + step, image("r" + step, side, [0, 0, 0], (x, y) => (share * 1.4 - 0.2 - lumps[y * side + x]) / 0.4 + 0.5)];
  }
  if (kind === "screen")
    return ["s" + step, image("s" + step, side, [0, 0, 0], (x, y) => (share - 0.5 + (Math.cos(((x + y) / 16) * Math.PI) + Math.cos(((x - y) / 16) * Math.PI)) / 4) / 0.1 + 0.5)];
  tooth ??= field([[256, 0.3], [128, 0.45], [32, 0.25]], 7);
  return ["p" + step, image("p" + step, side, [0, 0, 0], (x, y) => (level - tooth[y * side + x]) / 0.16 + 0.5)];
}
// Pigment that dried unevenly.
function pigment(strength) {
  const step = Math.round(clamp(strength) * 20);
  cloud ??= field([[8, 0.4], [20, 0.3], [64, 0.2], [256, 0.1]], 11);
  return ["w" + step, image("w" + step, side, [0, 0, 0], (x, y) => 1 - (step / 20) * 0.62 * cloud[y * side + x])];
}
const dab = (rgb) =>
  image("d" + rgb, 128, rgb, (x, y) => {
    const d = Math.hypot(x - 63.5, y - 63.5) / 63.5;
    return d >= 1 ? 0 : (Math.exp(-3.2 * d * d) - Math.exp(-3.2)) / (1 - Math.exp(-3.2));
  });
const rgb = (hex) => [1, 3, 5].map((i) => parseInt(color(hex).slice(i, i + 2), 16));
const mixed = (hex, { shade = 2, tone = 0 }, hue = 0) =>
  shade === 2 && !tone ? color(hex) : `rgb(${toned(shaded(rgb(hex).map((v) => v / 255), shade, hue), tone).map((v) => Math.round(v * 255)).join()})`;

// The coats of a variant from bottom to top, `scale` is the width of each. `soft` is the share of paper that
// soft dabs leave uncovered. `more` grows as the grain gets finer.
function variantRecipe(name, ink) {
  const texture = ink.texture ?? 0.58, more = 1.35 - 0.6 * texture;
  const coat = (alpha, paper, scale, rest) => ({ alpha, scale, ...(paper ? { paper: paper * more } : {}), ...rest }), lift = { lift: true };
  switch (name) {
    case "bleistift6b": return { grain: 0.375, coats: [coat(0.28, 0, 0.9), coat(0.55, 0.42, 1), coat(0.65, 0.6, 0.66)] };
    case "buntstift": return { grain: 0.3125, coats: [coat(0.3), coat(0.55, 0.5), coat(0.85, 0.66)] };
    case "kohleweich": return { kind: "rough", soft: 0.72, coats: [coat(0.5, 0.5, 0.98), coat(0.85, 0.36, 0.78)] };
    case "roetel": return { coats: [0.42, 0.6, 0.78].map((p) => coat(0.9, p)) };
    case "tuschpinsel": return { coats: [coat(1), coat(0.92, 0, 1, lift)] };
    case "gelstift": return { coats: [coat(1, 0, 1, { tone: -0.35 }), coat(1), coat(0.6, 0, 1, { white: true })] };
    case "trockenpinsel": return { grain: 0.625, coats: [coat(0.7, 0.6), coat(0.95, 0.8)] };
    case "gouache": return { coats: [coat(1), coat(0.55, 0, 1, { tone: 0.22 }), coat(0.5, 0, 1, { tone: -0.2 })] };
    case "oel": return { coats: [coat(1), coat(0.6, 0, 1, { tone: -0.42 }), coat(0.7, 0, 1, { tone: 0.5 })] };
    case "aquarellnass": return { mottle: texture, blotch: 1.25, soft: 0.8, coats: [coat(1, 0, 1), coat(0.15, 0, 0.95, lift), coat(0.14, 0, 0.87, lift), coat(0.13, 0, 0.74, lift)] };
    case "pastell": return { kind: "rough", soft: 0.7, coats: [coat(0.85, 0.72, 1), coat(0.9, 0.52, 0.82), coat(0.75, 0.26, 0.9, { tone: 0.38 })] };
    case "schwamm": return { kind: "rough", coats: [coat(1, 0.62), coat(0.9, 0, 1, lift)] };
    case "rauch": return { mottle: texture, blotch: 1.25, soft: 0.2, coats: [] };
    // Eight cells fill the tile. Whole points keep it in step with the pixels.
    case "halbton": return { kind: "screen", grain: Math.max(2, Math.round(ink.width / 7)) / 32, coats: [coat(1, 0.16, 1), coat(1, 0.36, 0.8), coat(1, 0.62, 0.5)] };
    case "neon": return { soft: 0.5, coats: [coat(1, 0, 0.23), coat(1, 0, 0.1, { tone: 0.8 })] };
    case "glitzer": return { coats: [coat(1), coat(1, 0, 1, { tone: 0.6 })] };
    case "blaetter": return { coats: [coat(1), coat(1, 0, 1, { tone: 0.5 })] };
    case "gras": return { coats: [coat(1, 0, 1, { tone: -0.3 }), coat(1), coat(1, 0, 1, { tone: 0.28 })] };
    case "kontur": return { coats: [coat(1), coat(1, 0, 1, lift)] };
    default: return { coats: [coat(1)] };
  }
}
// Where and how large the soft dab of a sample is.
function dabOf(s, name) {
  if (name === "aquarellnass" || name === "neon") return { ...s, radius: s.radius * 1.35 };
  if (name !== "rauch") return { ...s, radius: s.radius * 1.1 };
  const random = seed(s.index), far = random() * 0.6, a = random() * 2 * Math.PI;
  return { ...s, x: s.x + far * s.radius * Math.cos(a), y: s.y + far * s.radius * Math.sin(a), radius: s.radius * (0.3 + 0.55 * random()) };
}
// One coat of colour. Paper lets it through only in part, lifting takes colour away again.
function recipe(ink) {
  const texture = ink.texture ?? 0.58, more = 1.35 - 0.6 * texture, steps = [1, 2, 3, 4, 5, 6, 7, 8];
  const plain = (...alphas) => alphas.map((alpha) => ({ scale: 1, alpha }));
  if (ink.tip == null && ink.nib === "pencil") return { grain: 0.3125, coats: [{ scale: 1.12, alpha: 0.62, paper: 0.55 }, { scale: 0.74, alpha: 0.8, paper: 0.8 }] };
  switch (ink.tip) {
    case "Kreide":
      return { coats: [[1, 0.26], [0.88, 0.52], [0.7, 0.72]].map(([scale, p]) => ({ scale, alpha: 1, paper: p * more })) };
    case "Kohle":
      return { coats: [{ scale: 0.94, alpha: 0.42, paper: 0.85 }, ...[[1, 0.2], [0.8, 0.4], [0.52, 0.58]].map(([scale, p]) => ({ scale, alpha: 0.85, paper: p * more }))] };
    // Pigment gathers at the rim, so the inside is thinned step by step.
    case "Lasur":
      return { mottle: texture, coats: [{ scale: 1, alpha: 1 }, ...steps.map((k) => ({ scale: 1 - k * 0.045, alpha: 0.075, lift: true }))] };
    case "Borsten":
      return { coats: plain(0.2, 0.45, 0.7, 0.95) };
    case "Sprühfarbe":
      return { coats: plain(0.35, 0.65, 0.95) };
    case "Licht":
      return { coats: [{ scale: 0.38, alpha: 0.85 }, { scale: 0.17, alpha: 1, white: true }] };
    case "Airbrush":
      return { coats: [] };
    default:
      return { coats: plain(1) };
  }
}

const ground = 99; // Paint between the bristles. Its ends are straight.
function build(t) {
  const { ink } = t, { tip } = ink, variant = variantOf(ink), texture = ink.texture ?? 0.58;
  const { coats: plain, grain = 0.5, mottle = 0, blotch = 0.625, kind, soft = { Airbrush: 0.1, Licht: 0.16 }[tip] } = variant ? variantRecipe(variant, ink) : recipe(ink);
  // Every jittered colour gets its own set of coats.
  const tinted = ink.hueJitter > 0 && stamps(ink) && tip !== "Airbrush" && tip !== "Licht", home = tinted ? 2 * plain.length : 0;
  const coats = tinted ? Array.from({ length: shades }, (_, shade) => plain.map((c) => ({ ...c, shade }))).flat() : plain;
  const samples = tip == null ? penSamples(t) : brushSamples(t);
  const varied = stamps(ink) && [ink.scatter, ink.sizeJitter, ink.angleJitter, ink.hueJitter].some((v) => v != null);
  const stamped = varied ? samples.map((s) => jittered(s, ink)) : samples;
  let shift = home;
  const layers = coats.map(() => []), paths = coats.map(() => null), lanes = new Map();
  const on = (k) => (paths[k + shift] ??= new Path2D());
  const disk = (k, x, y, r) => {
    const p = on(k);
    p.moveTo(x + r, y);
    p.arc(x, y, r, 0, 2 * Math.PI);
  };
  const shape = (k, ...points) => {
    const p = on(k);
    points.forEach((q, i) => (i ? p.lineTo(q[0], q[1]) : p.moveTo(q[0], q[1])));
    p.closePath();
  };
  // Any outline. All of them turn the same way round, otherwise overlaps would cancel out.
  const outline = (k, points) => {
    const area = points.reduce((sum, a, i) => sum + a[0] * points[(i + 1) % points.length][1] - points[(i + 1) % points.length][0] * a[1], 0);
    shape(k, ...(area < 0 ? points.toReversed() : points));
  };
  let section = false;
  // A band of changing width with round ends. Neighbours share their edge.
  function strand(lane, layer, x, y, r) {
    const a = lanes.get(lane);
    if (!a) return void lanes.set(lane, { x, y, r, layer, angle: null });
    if (Math.hypot(x - a.x, y - a.y) <= 0.0001) return;
    const angle = Math.atan2(y - a.y, x - a.x), nx = Math.sin(angle), ny = -Math.cos(angle);
    const d = a.angle == null ? Infinity : angle - a.angle, turn = Math.abs(d === Infinity ? d : d - 2 * Math.PI * Math.round(d / (2 * Math.PI)));
    if (turn > 0.4) {
      a.left = [a.x + nx * a.r, a.y + ny * a.r];
      a.right = [a.x - nx * a.r, a.y - ny * a.r];
    }
    if (section || (turn > 0.4 && (lane !== ground || a.angle != null))) disk(layer, a.x, a.y, a.r);
    const left = [x + nx * r, y + ny * r], right = [x - nx * r, y - ny * r];
    shape(layer, a.left, left, right, a.right);
    lanes.set(lane, { x, y, r, layer, angle, left, right });
  }
  let broad;
  function drawVariant(s, sample, { cos, sin, way, point }) {
    const { x, y, radius: r } = s, curve = (f, lane) => drift(way * f, lane), { PI } = Math;
    // Hairs side by side. Each has its own width, zero where it has run dry.
    const hairs = (n, spread, wander, size) => {
      for (let i = 0; i < n; i++) {
        const [layer, width] = size(i);
        strand(i, layer, ...point(0, ((i / (n - 1)) * 2 - 1) * spread + (curve(0.4, i + 40) - 0.5) * wander), r * Math.max(0, width));
      }
    };
    switch (variant) {
      case "bleistift6b": case "kohleweich": case "pastell": case "halbton":
        plain.forEach((c, k) => strand(k, k, x, y, r * c.scale));
        break;
      case "buntstift":
        strand(ground, 0, x, y, r * 0.97);
        strand(50, 1, x, y, r);
        hairs(6, 0.8, 0.2, (i) => [2, 0.05 + 0.16 * curve(0.5, i)]);
        break;
      case "roetel":
        hairs(9, 0.9, 0.05, (i) => [(i * 4) % 3, 0.06 + 0.1 * curve(0.3, i)]);
        break;
      case "tuschpinsel": {
        // Pressure counts twice. The further the way, the more hairs leave gaps.
        const wide = r * Math.max(0.05, (r * 2) / Math.max(0.01, ink.width)) ** 0.45;
        strand(50, 0, x, y, wide);
        for (let i = 0; i < 9; i++) {
          const dry = curve(0.28, i) + Math.min(0.5, way * 0.016) - 0.78, place = (i - 4) * 0.2 + (curve(0.5, i + 40) - 0.5) * 0.14;
          strand(i, 1, x - sin * wide * place, y + cos * wide * place, wide * Math.min(0.075, Math.max(0, dry * 0.28)));
        }
        break;
      }
      case "gelstift": {
        const wet = r * (0.92 + 0.1 * curve(0.5, 1));
        strand(0, 0, x, y, wet);
        strand(1, 1, x, y, wet * 0.76);
        // The gloss always lies towards the top left.
        strand(2, 2, x - wet * 0.25, y - wet * 0.3, wet * (0.08 + 0.12 * curve(0.9, 2)));
        break;
      }
      case "spitzfeder":
        // Hairlines sideways and upwards, swelling on the way down.
        strand(0, 0, x, y, r * (0.1 + 0.9 * (samples.length === 1 ? 0.5 : Math.max(0, sin)) ** 1.25));
        break;
      case "trockenpinsel":
        hairs(18, 0.96, 0.1, (i) => {
          const wet = drift(way * 0.7 + i * 7.3, i) * 1.7 - 0.25 - texture * 0.5 - Math.min(0.25, way * 0.008);
          return [(i * 5) % 2, (0.035 + 0.05 * drift(i * 3.7, 77)) * Math.min(1, Math.max(way === 0 ? 0.5 : 0, wet * 3))];
        });
        break;
      case "gouache":
        strand(ground, 0, x, y, r * (0.88 + 0.06 * curve(1.1, 90)));
        [-0.8, 0.8].forEach((side, i) => strand(50 + i, 0, ...point(0, side), r * (0.08 + 0.13 * curve(1.9, 80 + i))));
        hairs(9, 0.76, 0.12, (i) => [1 + (i % 2), 0.13 * clamp(curve(0.22, i) * 1.8 - 0.55)]);
        break;
      case "oel":
        strand(ground, 0, x, y, r * 0.9);
        // Ridges of thick paint: every furrow has a lit edge beside it.
        for (let i = 0; i < 7; i++) {
          const place = (i - 3) * 0.27 + (curve(0.45, i + 40) - 0.5) * 0.22, deep = 0.018 + 0.075 * curve(0.5, i);
          strand(i, 1, ...point(0, place), r * deep);
          strand(i + 10, 2, ...point(0, place - deep - 0.035), r * (0.012 + 0.05 * curve(0.7, i + 10)));
          strand(i + 20, 0, ...point(0, (i - 3) * 0.31), r * (0.03 + 0.06 * curve(0.6, i + 20)));
        }
        break;
      case "aquarellnass": {
        const p = point(0, (curve(0.5, 3) - 0.5) * 0.3), edge = r * (0.72 + 0.34 * curve(1.3, 1));
        plain.forEach((c, k) => strand(k, k, ...p, edge * c.scale));
        if (s.index % 11 === 3 && !s.edge) {
          const random = seed(s.index), side = random() < 0.5 ? -1 : 1;
          disk(0, ...point(random() - 0.5, side * (1.05 + 0.3 * random())), r * (0.02 + 0.07 * random()));
        }
        break;
      }
      case "schwamm": {
        // Patches of foam, then pores that stay open.
        const random = seed(s.index);
        for (let k = 0; k < 16; k++) {
          const pore = k >= 7, far = Math.sqrt(random()) * (pore ? 0.9 : 0.7), a = random() * 2 * PI, size = random();
          disk(pore ? 1 : 0, ...point(far * Math.cos(a), far * Math.sin(a)), r * (pore ? 0.03 + 0.12 * size * size : 0.18 + 0.2 * size));
        }
        break;
      }
      case "farbspritzer": {
        const random = seed(s.index);
        for (let k = 0; k < 9; k++) {
          const far = random() ** 0.7 * 1.35, a = random() * 2 * PI, size = 0.025 + 0.24 * random() ** 5, p = point(far * Math.cos(a), far * Math.sin(a));
          disk(0, ...p, r * size);
          // Fast drops leave a tail that points outwards.
          if (random() < 0.4) {
            const long = r * size * (1.6 + 2.2 * random()), u = Math.cos(a + s.angle), v = Math.sin(a + s.angle), half = r * size * 0.9;
            outline(0, [[p[0] - v * half, p[1] + u * half], [p[0] + v * half, p[1] - u * half], [p[0] + u * long, p[1] + v * long]]);
          }
        }
        break;
      }
      case "neon":
        // Two tubes side by side. They stay calm, only their shine is jittered.
        for (const tube of [0, 1]) {
          const away = sample.radius * (tube ? 0.46 : -0.46);
          plain.forEach((c, k) => strand(tube * 2 + k, k, sample.x - Math.sin(sample.angle) * away, sample.y + Math.cos(sample.angle) * away, sample.radius * c.scale));
        }
        break;
      case "glitzer": {
        const random = seed(s.index);
        for (let k = 0; k < 5; k++) {
          const center = point((random() - 0.5) * 1.3, (random() - 0.5) * 1.9), size = r * (k ? 0.04 + 0.16 * random() ** 2 : 0.35 + 0.45 * random()), turn = s.angle - sample.angle + (random() - 0.5) * 0.3;
          const rays = (layer, size) => outline(layer, Array.from({ length: 8 }, (_, j) => {
            const a = (j * PI) / 4 + turn, far = size * (j % 2 ? 0.17 : j % 4 ? 1 : 0.72);
            return [center[0] + Math.cos(a) * far, center[1] + Math.sin(a) * far];
          }));
          rays(0, size);
          if (!k) rays(1, size * 0.5);
        }
        break;
      }
      case "kreuzschraffur": {
        const random = seed(s.index);
        for (const side of [-1, 1]) {
          const a = side * 0.9 + (random() - 0.5) * 0.14, front = 0.72 + 0.28 * random(), back = 0.72 + 0.28 * random(), u = Math.cos(a), v = Math.sin(a), thick = 0.055, thin = 0.02;
          outline(0, [
            point(u * front - v * thin, v * front + u * thin), point(u * front + v * thin, v * front - u * thin), point(-u * back * 0.3 + v * thick, -v * back * 0.3 - u * thick),
            point(-u * back + v * thin, -v * back - u * thin), point(-u * back - v * thin, -v * back + u * thin), point(-u * back * 0.3 - v * thick, -v * back * 0.3 + u * thick),
          ]);
        }
        break;
      }
      case "blaetter": {
        const own = shift;
        shift = home;
        strand(ground, 0, sample.x, sample.y, sample.radius * 0.05);
        shift = own;
        if (s.index % 4 || s.edge) break;
        const random = seed(s.index), side = s.index % 8 ? -1 : 1, a = s.angle + side * (0.75 + 0.3 * random()), long = r * (0.85 + 0.35 * random()), steps = 8;
        const leaf = (layer, from, to, wide) => {
          const edge = (k, sign) => {
            // Widest before the middle, pointed at the end, slightly bent.
            const f = k / steps, w = sign * wide * Math.sin(PI * f ** 0.75) * (1 - 0.25 * f) + side * 0.12 * f * f, l = from + (to - from) * f;
            return [x + long * (l * Math.cos(a) - w * Math.sin(a)), y + long * (l * Math.sin(a) + w * Math.cos(a))];
          };
          const all = Array.from({ length: steps + 1 }, (_, k) => k);
          outline(layer, [...all.map((k) => edge(k, 1)), ...all.slice(1, -1).reverse().map((k) => edge(k, -1))]);
        };
        leaf(0, 0.06, 1, 0.24);
        leaf(1, 0.12, 0.86, 0.022);
        break;
      }
      case "gras": {
        const random = seed(s.index);
        for (let k = 0; k < 4; k++) {
          const u = x + r * (random() - 0.5) * 0.7, v = y + r * (0.62 + 0.25 * random()), high = r * (0.7 + 1.1 * random() ** 1.5);
          const a = (random() - 0.5) * 0.5 + s.angle - sample.angle, bend = (random() - 0.5) * 0.9, wide = r * (0.03 + 0.03 * random());
          const blade = (f, sign) => {
            const p = bend * high * f * f * 0.6 + sign * wide * (1 - f * f), q = -high * f;
            return [u + p * Math.cos(a) - q * Math.sin(a), v + p * Math.sin(a) + q * Math.cos(a)];
          };
          outline(k % 3, [...[0, 0.25, 0.5, 0.75, 1].map((f) => blade(f, 1)), ...[0.75, 0.5, 0.25, 0].map((f) => blade(f, -1))]);
        }
        break;
      }
      case "kontur":
        strand(0, 0, x, y, r);
        strand(1, 1, x, y, Math.max(0.05, r - Math.max(0.7, ink.width * 0.09)));
    }
  }
  stamped.forEach((s, number) => {
    // Many short paths are filled faster than one with thousands of overlapping parts.
    section = number > 0 && number % (variant === "schwamm" ? 8 : 40) === 0;
    if (section) paths.forEach((p, k) => p && (layers[k].push(p), (paths[k] = null)));
    if (tinted) shift = s.shade * plain.length;
    const sample = samples[number], { x, y, radius: r } = s, cos = Math.cos(s.angle), sin = Math.sin(s.angle), way = s.distance / Math.max(0.01, ink.width);
    const point = (along, across) => [x + r * (along * cos - across * sin), y + r * (along * sin + across * cos)];
    if (variant) return drawVariant(s, sample, { cos, sin, way, point });
    switch (tip ?? null) {
      // The core of a light stays calm, only its shine is jittered.
      case null: case "Kreide": case "Kohle": case "Licht":
        coats.forEach((c, k) => strand(k, k, sample.x, sample.y, sample.radius * c.scale));
        break;
      case "Airbrush":
        break;
      case "Lasur": {
        const edge = 1 - texture * 0.2 * drift(way * 1.7, 1);
        coats.forEach((c, k) => strand(k, k, x, y, r * edge * c.scale));
        break;
      }
      case "Bandzug": {
        // A flat pen held at a fixed angle.
        const a = [x + 0.8 * r, y - 0.52 * r], b = [x - 0.8 * r, y + 0.52 * r];
        if (broad) {
          const [c, d] = broad;
          if ((a[0] - d[0]) * (b[1] - c[1]) - (a[1] - d[1]) * (b[0] - c[0]) > 0) shape(0, c, a, b, d);
          else shape(0, d, b, a, c);
        }
        broad = [a, b];
        [a, [x, y], b].forEach((p, k) => strand(k, 0, ...p, r * 0.07));
        break;
      }
      case "Doppelspur":
        for (const k of [0, 1]) strand(k, 0, ...point(0, k ? 0.58 : -0.58), r * 0.19);
        break;
      case "Welle":
        strand(0, 0, ...point(0, 0.62 * Math.sin(way * 3)), r * 0.15);
        break;
      case "Borsten":
        strand(ground, 0, x, y, r * 0.86);
        for (let k = 0; k < 19; k++) {
          // Hairs run dry and take up colour again gradually.
          const wet = drift(way * 0.55 + k * 7.3, k) * 1.5 - texture * 0.75, shift = (drift(way * 0.4, k + 40) - 0.5) * 0.07;
          strand(k, 1 + ((k * 7) % 3), ...point(0, (k - 9) * 0.102 + shift), r * (0.045 + 0.055 * drift(k * 3.7, 77)) * clamp(wet * 2.5));
        }
        break;
      case "Sprühfarbe": {
        const random = seed(s.index);
        for (let k = 0; k < 26; k++) {
          const far = random() ** 0.72 * (0.72 + texture * 0.36), angle = random() * 2 * Math.PI, size = 0.014 + 0.05 * random() ** 4;
          disk(k % 3, ...point(far * Math.cos(angle), far * Math.sin(angle)), Math.max(0.22, r * size));
        }
        break;
      }
      case "Perlen":
        disk(0, x, y, r * 0.72);
        break;
      case "Sterne":
        shape(0, ...Array.from({ length: 10 }, (_, j) => {
          const a = (j * Math.PI) / 5 - Math.PI / 2 + s.angle - sample.angle, size = r * (j % 2 ? 0.43 : 1);
          return [x + Math.cos(a) * size, y + Math.sin(a) * size];
        }));
        break;
      case "Kreuze": case "Striche": case "Schraffur":
        for (const angle of tip === "Kreuze" ? [0.785, -0.785] : [tip === "Schraffur" ? -1.12 : 0]) {
          const u = Math.cos(angle) * 0.86, v = Math.sin(angle) * 0.86, w = tip === "Schraffur" ? 0.12 : 0.23;
          shape(0, point(u - v * w, v + u * w), point(u + v * w, v - u * w), point(-u + v * w, -v - u * w), point(-u - v * w, -v + u * w));
        }
        break;
      // "Tusche", and what a newer app may bring.
      default:
        strand(0, 0, x, y, r * (0.33 + 0.67 * Math.abs(Math.sin(s.angle - 0.35))));
    }
  });
  shift = home;
  for (const [key, a] of lanes) if (key !== ground) disk(a.layer, a.x, a.y, a.r);
  paths.forEach((p, k) => p && layers[k].push(p));
  // The regular distance. First and last step are shorter and differ after erasing.
  const gap = samples.length > 3 ? samples[2].distance - samples[1].distance : variant && samples.length === 1 ? ink.width : ink.width * (ink.spacing ?? 0.17);
  return {
    coats, layers, grain, mottle, blotch, kind, dabs: soft == null ? [] : variant ? stamped.map((s) => dabOf(s, variant)) : stamped,
    flow: 1 - (soft ?? 1) ** Math.min(1, (gap / Math.max(0.001, ink.width)) * 2),
    // The grain belongs to the place where the stroke began. It must not swim while drawing.
    anchor: t.grain ?? t.points[0] ?? [0, 0],
  };
}

let spare;
const sheet = (w, h) => {
  spare ??= new OffscreenCanvas(1, 1);
  spare.width = w; // Also clears it.
  spare.height = h;
  return spare.getContext("2d");
};
export function gradient(c, ink, [w, h], coat = {}) {
  const g = c.createLinearGradient(0, 0, w, h);
  g.addColorStop(0, mixed(ink.color, coat, ink.hueJitter));
  g.addColorStop(1, mixed(ink.end, coat, ink.hueJitter));
  return g;
}
// Fills a new canvas of the given place, density in pixels per point.
function render(t, geo, [x, y, w, h], density) {
  const size = [Math.max(1, Math.round(w * density)), Math.max(1, Math.round(h * density))];
  const picture = new OffscreenCanvas(...size), c = picture.getContext("2d"), { ink } = t, box = t.box[1];
  const place = (c) => c.setTransform(density, 0, 0, density, -x * density, -y * density);
  const tile = (c, [key, whole], unit) => {
    const pixels = Math.round(side * unit * density), small = pixels < side;
    const pattern = c.createPattern(small ? reduced(key, whole, pixels) : whole, "repeat");
    if (small) unit *= side / pixels;
    // The app draws its grain bottom up.
    pattern.setTransform(new DOMMatrix([unit, 0, 0, -unit, geo.anchor[0], geo.anchor[1]]));
    c.globalCompositeOperation = "destination-in";
    c.globalAlpha = 1;
    c.fillStyle = pattern;
    c.fillRect(x, y, w, h);
  };
  place(c);
  if (geo.dabs.length) {
    const a = rgb(ink.color), b = rgb(ink.end), square = Math.max(0.001, box[0] ** 2 + box[1] ** 2);
    c.globalAlpha = geo.flow;
    for (const s of geo.dabs) {
      if (s.x + s.radius < x || s.y + s.radius < y || s.x - s.radius > x + w || s.y - s.radius > y + h) continue;
      const f = ink.gradient ? Math.round(clamp((s.x * box[0] + s.y * box[1]) / square) * 24) / 24 : 0;
      const tint = a.map((v, i) => Math.round(v + (b[i] - v) * f));
      c.drawImage(dab(s.shade == null ? tint : shaded(tint.map((v) => v / 255), s.shade, ink.hueJitter).map((v) => Math.round(v * 255))), s.x - s.radius, s.y - s.radius, s.radius * 2, s.radius * 2);
    }
  }
  geo.layers.forEach((sections, k) => {
    if (!sections.length) return;
    const coat = geo.coats[k], grouped = coat.paper != null || (coat.alpha < 1 && sections.length > 1), on = grouped ? sheet(...size) : c;
    c.globalAlpha = coat.alpha;
    c.globalCompositeOperation = coat.lift ? "destination-out" : "source-over";
    if (grouped) place(on);
    on.fillStyle = coat.white ? "#fff" : ink.gradient && !coat.lift ? gradient(on, ink, box, coat) : mixed(ink.color, coat, ink.hueJitter);
    for (const path of sections) on.fill(path);
    if (!grouped) return;
    if (coat.paper != null) tile(on, paper(coat.paper, geo.kind), geo.grain);
    c.setTransform(1, 0, 0, 1, 0, 0);
    c.drawImage(spare, 0, 0);
    place(c);
  });
  if (geo.mottle > 0) tile(c, pigment(geo.mottle), geo.blotch);
  return picture;
}

// Geometry and pictures by object. The key notices changes in place, moving the box is none.
const known = new WeakMap(), pictures = new Set();
let held = 0;
const limit = 160e6;
export const forgetBrushes = () => pictures.forEach(drop);
export const signature = (t) => {
  const p = t.points, w = t.tiltWidths;
  return JSON.stringify([t.ink, t.kind, p.length, p[0], p[p.length >> 1], p.at(-1), w?.length, w?.at(-1), t.strokeStart, t.strokeLength, t.grain, t.box[1]]);
};
function drop(entry) {
  if (!pictures.delete(entry)) return;
  held -= entry.picture.width * entry.picture.height * 4;
  entry.picture = null;
}
function entryOf(t) {
  let entry = known.get(t);
  const key = signature(t);
  if (entry?.key === key && entry.points === t.points) return entry;
  if (entry) drop(entry);
  known.set(t, (entry = { key, points: t.points, geo: build(t), picture: null }));
  return entry;
}
// Expects the corner of the box at 0, 0.
export function drawBrush(c, t) {
  const entry = entryOf(t), { geo } = entry, { ink } = t, opacity = clamp(ink.opacity ?? 1);
  // Handwriting stays sharp as an outline. Only the elaborate brushes become images.
  if (ink.tip == null && !geo.coats.some((k) => k.paper != null) && opacity === 1) {
    c.fillStyle = ink.gradient ? gradient(c, ink, t.box[1]) : color(ink.color);
    for (const path of geo.layers[0]) c.fill(path);
    return;
  }
  const m = c.getTransform(), scale = Math.sqrt(Math.abs(m.a * m.d - m.b * m.c));
  if (!(scale > 0) || !Number.isFinite(scale)) return;
  // The next half power of two, so zooming rarely renders again.
  const density = 2 ** (Math.ceil(Math.log2(scale) * 2 - 0.001) / 2), [ax, ay] = geo.anchor;
  // Pressure can widen pens beyond their box.
  const room = ink.width * (ink.tip == null ? 0.8 : 0.4 + (stamps(ink) ? 0.5 * (ink.scatter ?? 0) : 0));
  const edges = [-room, -room, t.box[1][0] + room, t.box[1][1] + room];
  // Pixels are counted from the start of the stroke, in steps of four, so erasing does not shift the grain.
  const snap = ([l, u, r, b]) => {
    const s = (v, a, up) => a + ((up ? Math.ceil : Math.floor)(((v - a) * density) / 4) * 4) / density;
    const [x, y] = [s(l, ax), s(u, ay)];
    return [x, y, s(r, ax, true) - x, s(b, ay, true) - y];
  };
  let area = snap(edges);
  // Too large at this zoom: only what is on the canvas, with some room for moving.
  if (area[2] * area[3] * density * density > 6e6 || Math.max(area[2], area[3]) * density > 8192) {
    const inv = m.inverse(), { width, height } = c.canvas;
    const seen = [[0, 0], [width, 0], [0, height], [width, height]].map(([x, y]) => inv.transformPoint({ x, y }));
    const xs = seen.map((p) => p.x), ys = seen.map((p) => p.y);
    const view = [Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys)];
    const cut = (more) => {
      const dx = (view[2] - view[0]) * more, dy = (view[3] - view[1]) * more;
      return [Math.max(edges[0], view[0] - dx), Math.max(edges[1], view[1] - dy), Math.min(edges[2], view[2] + dx), Math.min(edges[3], view[3] + dy)];
    };
    const need = cut(0), old = entry.area;
    if (need[0] >= need[2] || need[1] >= need[3]) return;
    const enough = entry.picture && entry.density === density && old[0] <= need[0] && old[1] <= need[1] && old[0] + old[2] >= need[2] && old[1] + old[3] >= need[3];
    area = enough ? old : snap(cut(0.25));
  }
  if (!entry.picture || entry.density !== density || entry.area.some((v, i) => v !== area[i])) {
    drop(entry);
    Object.assign(entry, { picture: render(t, geo, area, density), area, density });
    held += entry.picture.width * entry.picture.height * 4;
  }
  pictures.delete(entry); // Used last, dropped last.
  pictures.add(entry);
  for (const old of pictures) {
    if (held <= limit || old === entry) break;
    drop(old);
  }
  c.globalAlpha *= opacity;
  c.imageSmoothingQuality = "high";
  c.drawImage(entry.picture, ...entry.area);
}
