import { cut } from "./course-tools.js";

const $ = (selector) => document.querySelector(selector);

// A pen move only extends the live stroke. Composite the full page once on release,
// so text and transparent corrections keep their original stacking order.
export function courseDrawing({ canvas, ctx, draw, changed, layerBox, correcting, page, active, busy, remember }) {
  let pointer, last, frame, path, painted;
  function repaint() {
    frame ??= requestAnimationFrame(() => {
      frame = null;
      if (!path) return draw();
      ctx.strokeStyle = path.color;
      ctx.lineWidth = path.width * 2;
      ctx.beginPath();
      for (let i = painted; i < path.points.length; i++) {
        const [x, y] = path.points[i];
        ctx.lineTo(x * canvas.width, y * canvas.height);
      }
      ctx.stroke();
      painted = path.points.length - 1;
    });
    changed();
  }
  const point = (e) => {
    const b = canvas.getBoundingClientRect(),
      clamp = (v) => Math.min(1, Math.max(0, v));
    return [
      clamp((e.clientX - b.left) / b.width),
      clamp((e.clientY - b.top) / b.height),
    ];
  };
  function rub(p, [x, y]) {
    const size = Number($("#rub").value), radius = size || 10;
    const { width, height } = canvas.getBoundingClientRect();
    const steps = Math.max(1, Math.ceil(Math.hypot((x - last[0]) * width, (y - last[1]) * height) / radius));
    for (let i = 1; i <= steps; i++) {
      const u = last[0] + (x - last[0]) * i / steps, v = last[1] + (y - last[1]) * i / steps;
      p.strokes = p.strokes.flatMap((s) => cut(s, u, v, width, height, radius + s.width * width / canvas.width, !size));
      p.texts = p.texts.filter((t) => {
        ctx.font = t.size * 2 + "px system-ui";
        return (t.y - v) * height > radius || (v - t.y) * height > radius + t.size * 2 * height / canvas.height ||
          (t.x - u) * width > radius || (u - t.x) * width > radius + ctx.measureText(t.text).width * width / canvas.width;
      });
    }
    last = [x, y];
  }
  canvas.onpointerdown = (e) => {
    if (busy() || pointer != null || !e.isPrimary || e.button !== 0) return;
    if (correcting && layerBox && !layerBox.checked) { layerBox.checked = true; draw(); }
    const p = page(), [x, y] = point(e), color = $("[type=color]").value;
    const text = $("#insertText").value;
    if (active() === "text" && !text.trim()) return $("#insertText").focus();
    // Completed strokes and texts never mutate. Keep just the previous arrays for undo.
    remember({ strokes: p.strokes.slice(), texts: p.texts.slice() });
    if (active() === "text") p.texts.push({ x, y, text, color, size: 17 });
    else {
      pointer = e.pointerId;
      canvas.setPointerCapture(pointer);
      if (active() === "erase") {
        last = [x, y];
        rub(p, last);
      } else {
        painted = 0;
        path = { color, width: +$("[type=range]").value, points: [[x, y], [x, y]] };
        p.strokes.push(path);
      }
    }
    repaint();
  };
  canvas.onpointermove = (e) => {
    if (e.pointerId !== pointer) return;
    if (path) {
      const samples = e.getCoalescedEvents?.();
      for (const sample of samples?.length ? samples : [e]) path.points.push(point(sample));
    } else rub(page(), point(e));
    repaint();
  };
  canvas.onlostpointercapture = (event) => {
    if (pointer !== event.pointerId) return;
    if (frame != null) cancelAnimationFrame(frame);
    frame = pointer = path = null;
    draw();
  };
  return { busy: () => pointer != null };
}
