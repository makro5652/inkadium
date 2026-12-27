// Drawn pens for the tool bars. Same table as PenArt.swift: upright in a 24 unit square, the tip points down.
export const parts = {
  fountain: [["body", "M8 1 L16 1 L16 10 L8 10 Z"], ["ink", "M8.5 10 L15.5 10 Q16.5 15 12 23 Q7.5 15 8.5 10 Z"], ["line", "M12 22 L12 15"]],
  ball: [["body", "M8.5 1 L15.5 1 L15.5 13 L8.5 13 Z"], ["dark", "M8.5 13 L15.5 13 L13.2 19 L10.8 19 Z"], ["ink", "M10.8 19 L13.2 19 L12 23 Z"]],
  correct: [["ink", "M8.5 1 L15.5 1 L15.5 9 L8.5 9 Z"], ["body", "M8.5 9 L15.5 9 L15.5 13 L13.2 19 L10.8 19 L8.5 13 Z"], ["ink", "M10.8 19 L13.2 19 L12 23 Z"]],
  pencil: [["ink", "M8 1 L16 1 L16 13 L14 11.5 L12 13 L10 11.5 L8 13 Z"], ["wood", "M8 13 L10 11.5 L12 13 L14 11.5 L16 13 L13.5 19 L10.5 19 Z"], ["ink", "M10.5 19 L13.5 19 L12 23 Z"], ["line", "M10.6 1 L10.6 11.5"], ["line", "M13.4 1 L13.4 11.5"]],
  brush: [["body", "M10.5 1 L13.5 1 L15 10 L9 10 Z"], ["dark", "M9 10 L15 10 L15.5 13 L8.5 13 Z"], ["ink", "M8.5 13 L15.5 13 Q17.5 18 12 23 Q6.5 18 8.5 13 Z"]],
  felt: [["ink", "M7 1 L17 1 L17 11 L7 11 Z"], ["dark", "M7 11 L17 11 L14.5 16.5 L9.5 16.5 Z"], ["ink", "M9.5 16.5 L14.5 16.5 L14.5 19 Q14.5 22 12 22 Q9.5 22 9.5 19 Z"]],
  marker: [["ink", "M6.5 1 L17.5 1 L17.5 9 L6.5 9 Z"], ["dark", "M6.5 9 L17.5 9 L15.5 15 L8.5 15 Z"], ["ink", "M8.5 15 L15.5 15 L15.5 18 L8.5 22.5 Z"]],
  eraser: [["body", "M7 2 L17 2 L17 13 L7 13 Z"], ["rubber", "M7 13 L17 13 L17 19 Q17 21 15 21 L9 21 Q7 21 7 19 Z"]],
  laser: [["body", "M9 1 L15 1 L15 13 L9 13 Z"], ["line", "M12 4 L12 6.5"], ["beam", "M10.5 16 L13.5 16 L13.5 19 L10.5 19 Z"], ["line", "M12 21 L12 23"], ["line", "M7 16 L8 17"], ["line", "M17 16 L16 17"]],
};
const tints = { body: "#f4f2ec", wood: "#f0cf9b", rubber: "#f2a0ae", beam: "#f0433a" };
// Two ball pens share a nib, the red one corrects.
export const artOf = (tool, ink) => tool === "Textmarker" ? "marker" : tool === "Marker" ? "felt" : ink.tip ? "brush" : ink.nib === "ball" && ink.color === "D33548" ? "correct" : parts[ink.nib] ? ink.nib : "fountain";
export function penArt(kind, color = "000000", solid = false) {
  const make = (name, o) => {
    const e = document.createElementNS("http://www.w3.org/2000/svg", name);
    for (const k in o) e.setAttribute(k, o[k]);
    return e;
  };
  const s = make("svg", { viewBox: "0 0 24 24", "aria-hidden": "true", class: "art" }), g = make("g", { transform: "rotate(42 12 12)" });
  for (const [role, d] of parts[kind]) {
    const tint = role === "ink" ? "#" + color : tints[role];
    g.append(make("path", { d, fill: (role === "dark" ? "currentColor" : tint && (solid || role === "ink" || role === "beam") ? tint : "none") }));
  }
  s.append(g);
  return s;
}
