package de.inkadium.app

import org.json.JSONObject
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/** Freehand to line, polygon, circle or rectangle, by the same rules as Polygons.swift. */
object Shapes {
    private fun regular(n: Int, m: Pt, r: Double, phase: Double) = List(n + 1) { (phase + 2 * PI * (it % n) / n).let { a -> Pt(m.x + cos(a) * r, m.y + sin(a) * r) } }
    private fun simplify(p: List<Pt>, eps: Double, depth: Int = 0): List<Pt> {
        val (a, b) = p.first() to p.last()
        if (p.size <= 2 || depth >= 8) return listOf(a, b)
        val (dx, dy) = b.x - a.x to b.y - a.y
        val l = max(1e-5, hypot(dx, dy))
        var best = eps
        var at = 0
        p.forEachIndexed { i, q -> val d = abs((q.x - a.x) * dy - (q.y - a.y) * dx) / l; if (d > best) { best = d; at = i } }
        return if (at > 0) simplify(p.subList(0, at + 1), eps, depth + 1).dropLast(1) + simplify(p.subList(at, p.size), eps, depth + 1) else listOf(a, b)
    }
    private fun corners(p: List<Pt>): List<Pt>? {
        fun far(q: Pt) = p.indices.maxBy { dist(p[it], q) }
        val a = far(p[0])
        val b = far(p[a])
        val size = dist(p[a], p[b])
        if (size <= 16 || dist(p.first(), p.last()) >= size * 0.22) return null
        val (lo, hi) = min(a, b) to max(a, b)
        val eps = size * 0.052
        val c = (simplify(p.subList(lo, hi + 1), eps).dropLast(1) + simplify(p.subList(hi, p.size) + p.subList(0, lo + 1), eps).dropLast(1)).toMutableList()
        while (c.size > 3) {
            val n = c.size
            val i = c.indices.firstOrNull { k ->
                val (o, q, r) = Triple(c[(k + n - 1) % n], c[k], c[(k + 1) % n])
                dist(o, q) < size * 0.1 || abs((q.x - o.x) * (r.y - o.y) - (q.y - o.y) * (r.x - o.x)) / max(1.0, dist(o, r)) < eps
            } ?: break
            c.removeAt(i)
        }
        val n = c.size
        if (n !in 3..6) return null
        val area = c.indices.sumOf { c[it].x * c[(it + 1) % n].y - c[(it + 1) % n].x * c[it].y }
        if (abs(area) <= 0.15 * size * size) return null
        if (area < 0) c.reverse()
        val m = Pt(c.sumOf { it.x } / n, c.sumOf { it.y } / n)
        var (x, y) = 0.0 to 0.0
        c.forEachIndexed { i, q ->
            val w = 2 * PI * i / n
            val (dx, dy) = q.x - m.x to q.y - m.y
            x += dx * cos(w) + dy * sin(w)
            y += dy * cos(w) - dx * sin(w)
        }
        val snap = PI / 12
        var phase = atan2(y, x)
        if (abs(phase - Math.round(phase / snap) * snap) < 0.11) phase = Math.round(phase / snap) * snap
        val fit = regular(n, m, hypot(x, y) / n, phase)
        if (c.indices.maxOf { dist(c[it], fit[it]) } < size * if (n == 6) 0.155 else 0.095) return fit
        if (n == 4) {
            val w = (dist(c[0], c[1]) + dist(c[3], c[2])) / 4
            val h = (dist(c[0], c[3]) + dist(c[1], c[2])) / 4
            val turn = atan2(c[1].y - c[0].y, c[1].x - c[0].x)
            val r = listOf(Pt(-w, -h), Pt(w, -h), Pt(w, h), Pt(-w, h)).map { Pt(m.x + it.x * cos(turn) - it.y * sin(turn), m.y + it.x * sin(turn) + it.y * cos(turn)) }
            if (c.indices.all { dist(c[it], r[it]) < size * 0.07 }) return r + r[0]
        }
        return c + c[0]
    }
    /** The shape a stroke looks like, or null. */
    fun found(t: Item): Item? {
        if (t.kind != "Stift" || t.ink.tip != null || t.points.size < 4) return null
        val (w, h) = t.box.w to t.box.h
        val (a, b) = t.points.first() to t.points.last()
        val d = dist(a, b)
        val plain = t.j.with { remove("tiltWidths") }
        val ink = t.ink.j.with { put("enabled", false); put("nib", "ball") }
        fun world(p: List<Pt>) = p.map { Pt(it.x + t.box.x, it.y + t.box.y) }
        if (d > 35 && t.points.all { abs((it.x - a.x) * (b.y - a.y) - (it.y - a.y) * (b.x - a.x)) / d < max(2.5, d * 0.025) }) return Item.path("Linie", world(listOf(a, b)), ink, null, plain.with { put("kind", "Linie") })
        corners(t.points)?.let { return Item.path("Linie", world(it), ink, null, plain.with { put("kind", "Linie") }) }
        if (min(w, h) <= 30 || d >= max(w, h) * 0.22) return null
        val norm = t.points.map { Pt(2 * it.x / w - 1, 2 * it.y / h - 1) }
        if (norm.map { (it.x < 0) to (it.y < 0) }.toSet().size < 4) return null
        val oval = norm.sumOf { abs(hypot(it.x, it.y) - 1) } / norm.size
        val rect = norm.sumOf { abs(max(abs(it.x), abs(it.y)) - 1) } / norm.size
        if (min(oval, rect) >= 0.11) return null
        return Item(plain.with { put("kind", if (oval < rect) "Ellipse" else "Rechteck").put("points", org.json.JSONArray()).put("ink", ink) })
    }
    /** While the pen stays down: the end of a line follows, everything else grows from its middle. */
    fun stretched(t: Item, a: Pt, b: Pt): Item {
        val world = t.points.map { Pt(it.x + t.box.x, it.y + t.box.y) }
        if (t.kind == "Linie" && world.size == 2) return Item.path("Linie", listOf(world[0], Pt(world[1].x + b.x - a.x, world[1].y + b.y - a.y)), t.ink.j, null, t.j)
        val c = t.box.middle
        val f = max(0.05, dist(b, c) / max(1.0, dist(a, c)))
        if (world.isEmpty()) return t.boxed(Box(c.x - t.box.w / 2 * f, c.y - t.box.h / 2 * f, t.box.w * f, t.box.h * f))
        return Item.path(t.kind, world.map { Pt(c.x + (it.x - c.x) * f, c.y + (it.y - c.y) * f) }, t.ink.j, null, t.j)
    }
}

/** The visible part of a picture: x, y, width and height as shares of the whole. */
val Item.crop: Box get() = j.optJSONArray("crop")?.let { c -> DoubleArray(4) { c.optJSONArray(it / 2)?.optDouble(it % 2) ?: if (it < 2) 0.0 else 1.0 }.let { Box(it[0], it[1], it[2], it[3]) } } ?: Box(0.0, 0.0, 1.0, 1.0)
/** Where the whole picture lies, before turning and scaling. */
val Item.whole: Box get() = crop.let { c -> (box.w / c.w to box.h / c.h).let { (w, h) -> Box(box.x - c.x * w, box.y - c.y * h, w, h) } }
/** What stays visible keeps its place on the sheet, notes keep their place on the picture. */
fun Item.cropped(u: Box): Item {
    val f = whole
    val r = Box(f.x + u.x * f.w, f.y + u.y * f.h, u.w * f.w, u.h * f.h)
    val c = turn(r.middle)
    val (dx, dy) = box.x - r.x to box.y - r.y
    return edit {
        put("box", box(c.x - r.w / 2, c.y - r.h / 2, r.w, r.h))
        if (u.x == 0.0 && u.y == 0.0 && u.w == 1.0 && u.h == 1.0) remove("crop") else put("crop", box5(u))
        obj("marks")?.let { m -> put("marks", JSONObject().also { n -> for (k in m.keys()) n.put(k, array(m.optJSONArray(k)?.objects().orEmpty().map { Item(it).moved(dx, dy).j })) }) }
    }
}
/** Shares need more digits than places on a sheet. */
private fun box5(b: Box): org.json.JSONArray = array(listOf(b.x to b.y, b.w to b.h).map { (p, q) -> array(listOf(Math.round(p * 1e6) / 1e6, Math.round(q * 1e6) / 1e6)) })
