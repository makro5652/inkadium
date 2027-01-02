package de.inkadium.app

import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

class Pt(val x: Double, val y: Double)
fun dist(a: Pt, b: Pt) = hypot(a.x - b.x, a.y - b.y)

class Box(val x: Double, val y: Double, val w: Double, val h: Double) {
    val r get() = x + w
    val b get() = y + h
    val middle get() = Pt(x + w / 2, y + h / 2)
    fun touches(o: Box) = x < o.r && o.x < r && y < o.b && o.y < b
    fun has(p: Pt, more: Double = 0.0) = p.x >= x - more && p.y >= y - more && p.x <= r + more && p.y <= b + more
    fun grown(d: Double) = Box(x - d, y - d, w + 2 * d, h + 2 * d)

    companion object {
        fun around(p: List<Pt>): Box {
            val x = p.minOf { it.x }
            val y = p.minOf { it.y }
            return Box(x, y, p.maxOf { it.x } - x, p.maxOf { it.y } - y)
        }
        fun of(a: Pt, b: Pt) = Box(min(a.x, b.x), min(a.y, b.y), abs(a.x - b.x), abs(a.y - b.y))
        fun hull(items: List<Item>): Box? = items.map { it.bounds }.let { l -> if (l.isEmpty()) null else around(l.flatMap { listOf(Pt(it.x, it.y), Pt(it.r, it.b)) }) }
    }
}

/** Like in a canvas: x' = a·x + c·y + e, y' = b·x + d·y + f. */
class Turn(val a: Double, val b: Double, val c: Double, val d: Double, val e: Double, val f: Double) {
    operator fun invoke(p: Pt) = Pt(a * p.x + c * p.y + e, b * p.x + d * p.y + f)
    fun back(): Turn {
        val n = (a * d - b * c).let { if (abs(it) < 1e-12) 1e-12 else it }
        return Turn(d / n, -b / n, -c / n, a / n, (c * f - d * e) / n, (b * e - a * f) / n)
    }
}

val papers = mapOf("A4 Hoch" to Pt(595.2755905511812, 841.8897637795276), "A4 Quer" to Pt(841.8897637795276, 595.2755905511812))
val blends = setOf("Multiplizieren", "Negativ multiplizieren", "Ineinanderkopieren", "Abdunkeln", "Aufhellen", "Farbe")
val strokeKinds = setOf("Stift", "Textmarker", "Marker")
val lineKinds = strokeKinds + setOf("Linie", "Pfeil", "Rechteck", "Ellipse")

class Ink(val j: JSONObject) {
    val color = j.text("color") ?: "000000"
    val end = j.text("end") ?: color
    val gradient = j.optBoolean("gradient")
    val width = j.optDouble("width", 2.5)
    val smooth = j.optDouble("smooth", 0.0)
    val enabled = j.optBoolean("enabled")
    val tip = j.text("tip")
    val nib = j.text("nib")
    val texture = j.optDouble("texture", 0.58)
    val tilt = j.optDouble("tilt", 0.0)
    val opacity = j.optDouble("opacity", 1.0).coerceIn(0.0, 1.0)

    companion object {
        fun base() = JSONObject().put("color", "000000").put("end", "00A991").put("gradient", false).put("width", 2.5).put("smooth", 25).put("enabled", true)
    }
}

/** One object on a sheet. */
class Item(val j: JSONObject) {
    val id: String = j.optString("id")
    val kind: String = j.optString("kind")
    val box: Box
    val sound: Boolean
    val ink = Ink(j.obj("ink") ?: JSONObject())
    val points: List<Pt>
    val widths: DoubleArray?
    val value: String = j.text("value") ?: ""
    val asset: String = j.text("asset") ?: ""
    val index = j.optInt("index", 1)
    val locked = j.optBoolean("locked")
    val hidden = j.optBoolean("hidden")
    val tape = j.isTape()
    val layer: String = j.text("layer") ?: "Notizen"
    val angle = j.optDouble("angle", 0.0)
    val sx = j.optDouble("sx", 1.0)
    val sy = j.optDouble("sy", 1.0)
    val fill = j.text("fill")
    val role = j.text("role")
    val group = j.text("group")
    val textWidth: Double? = if (j.isNull("textWidth")) null else j.optDouble("textWidth")
    val isStroke get() = kind in strokeKinds
    val isText get() = kind == "Text" && !j.optBoolean("formula")
    val isMedia get() = kind == "Bild" || kind == "PDF" && !j.isNull("pdfCount")

    init {
        val b = j.optJSONArray("box")
        val v = DoubleArray(4) { i -> b?.optJSONArray(i / 2)?.optDouble(i % 2) ?: Double.NaN }
        box = Box(v[0], v[1], v[2], v[3])
        val list = j.optJSONArray("points")
        points = List(list?.length() ?: 0) { i -> list!!.optJSONArray(i).let { Pt(it?.optDouble(0) ?: Double.NaN, it?.optDouble(1) ?: Double.NaN) } }
        val t = j.optJSONArray("tiltWidths")
        widths = if (t != null && t.length() == points.size && t.length() > 0) DoubleArray(t.length()) { t.optDouble(it, 1.0) } else null
        // Damaged objects are left out instead of stopping the page.
        sound = v.all { it.isFinite() } && kind.isNotEmpty() && ink.width.isFinite() && points.all { it.x.isFinite() && it.y.isFinite() }
    }

    val turned get() = angle != 0.0 || sx != 1.0 || sy != 1.0
    val turn: Turn by lazy {
        val m = box.middle
        val (co, si) = cos(angle) to sin(angle)
        val (a, b, c, d) = listOf(co * sx, si * sx, -si * sy, co * sy)
        Turn(a, b, c, d, m.x - a * m.x - c * m.y, m.y - b * m.x - d * m.y)
    }
    val bounds: Box by lazy {
        if (!turned) box else Box.around(listOf(Pt(box.x, box.y), Pt(box.r, box.y), Pt(box.r, box.b), Pt(box.x, box.b)).map { turn(it) })
    }
    val filtered: List<Pt> by lazy {
        if (kind == "Linie" || !ink.enabled || ink.smooth <= 0 || points.size < 3) points
        else points.toMutableList().also { out ->
            for (i in 1 until points.size - 1) {
                val p = out[i - 1]
                val q = points[i]
                val w = 1 - (0.88 * ink.smooth) / 100 / (1 + dist(p, q) / 28)
                out[i] = Pt(p.x + (q.x - p.x) * w, p.y + (q.y - p.y) * w)
            }
        }
    }
    /** Whatever drawing works out once: outlines, text lines, brush shapes. */
    @Volatile var look: Any? = null

    inline fun edit(change: JSONObject.() -> Unit) = Item(j.with(change))
    fun boxed(b: Box) = edit { put("box", box(b.x, b.y, b.w, b.h)) }
    fun moved(dx: Double, dy: Double) = boxed(Box(box.x + dx, box.y + dy, box.w, box.h))
    fun inked(change: JSONObject.() -> Unit) = edit { put("ink", ink.j.with(change)) }

    val closed: Boolean
        get() = kind == "Rechteck" || kind == "Ellipse" ||
            (isStroke || kind == "Linie") && points.size >= 4 && dist(points.first(), points.last()) <= max(4.0, ink.width * 0.6)

    /** Strokes of a tilted pencil are wider than their pen. 1 for every other stroke. */
    fun breadth(i: Int) = if (ink.tilt > 0) max(1.0, widths?.get(i) ?: 1.0) else 1.0
    fun touches(point: Pt, radius: Double): Boolean {
        val p = turn.back()(point)
        val (x, y) = p.x - box.x to p.y - box.y
        val near = radius / max(0.01, min(abs(sx), abs(sy)))
        fun within(d: Double) = x >= -d && y >= -d && x <= box.w + d && y <= box.h + d
        if (!within(near)) return false
        if (fill != null && closed && inside(x, y)) return true
        if (kind == "Rechteck" || kind == "Druckrahmen") return !within(-near - ink.width)
        if (!isStroke && kind != "Linie" && kind != "Pfeil") return true
        val pts = filtered
        return pts.indices.any { i ->
            val a = pts[max(0, i - 1)]
            val q = pts[i]
            val (dx, dy) = q.x - a.x to q.y - a.y
            val f = (((x - a.x) * dx + (y - a.y) * dy) / max(0.00001, dx * dx + dy * dy)).coerceIn(0.0, 1.0)
            hypot(x - a.x - f * dx, y - a.y - f * dy) < near + ink.width / 2 * breadth(i)
        }
    }
    /** Only the edge of the box, which is all that is seen of open tape. */
    fun onFrame(point: Pt, radius: Double): Boolean {
        val p = turn.back()(point)
        val (x, y) = p.x - box.x to p.y - box.y
        val near = radius / max(0.01, min(abs(sx), abs(sy)))
        fun within(d: Double) = x >= -d && y >= -d && x <= box.w + d && y <= box.h + d
        return within(near) && !within(-near)
    }
    private fun inside(x: Double, y: Double): Boolean {
        if (kind == "Rechteck") return x >= 0 && y >= 0 && x <= box.w && y <= box.h
        if (kind == "Ellipse") return (x / box.w * 2 - 1).let { it * it } + (y / box.h * 2 - 1).let { it * it } <= 1
        var winding = 0
        filtered.forEachIndexed { i, q ->
            val p = filtered[if (i == 0) filtered.size - 1 else i - 1]
            if ((p.y <= y) != (q.y <= y) && x < p.x + (y - p.y) / (q.y - p.y) * (q.x - p.x)) winding += if (q.y > p.y) 1 else -1
        }
        return winding != 0
    }

    /** Turned and scaled around a point of the sheet. */
    fun around(pivot: Pt, by: Double = 0.0, factor: Double = 1.0): Item {
        val m = box.middle
        val (dx, dy) = m.x - pivot.x to m.y - pivot.y
        val (co, si) = cos(by) * factor to sin(by) * factor
        val n = moved(pivot.x + dx * co - dy * si - m.x, pivot.y + dx * si + dy * co - m.y)
        return n.edit {
            if (by != 0.0) put("angle", (angle + by).rem(2 * PI))
            if (factor != 1.0) put("sx", sx * factor).put("sy", sy * factor)
        }
    }

    companion object {
        /** All fields the apps need to read an object. */
        fun make(kind: String, b: Box, ink: JSONObject = Ink.base(), more: JSONObject.() -> Unit = {}) = Item(
            JSONObject().put("id", newID()).put("kind", kind).put("box", box(b.x, b.y, b.w, b.h)).put("points", JSONArray()).put("value", "").put("asset", "")
                .put("index", 1).put("locked", false).put("hidden", false).put("ink", ink).apply(more),
        )
        /** Points of the sheet become the box and points relative to it. */
        fun path(kind: String, points: List<Pt>, ink: JSONObject, widths: List<Double>? = null, from: JSONObject? = null): Item {
            val reach = if (ink.optDouble("tilt", 0.0) > 0) max(1.0, widths?.maxOrNull() ?: 1.0) else 1.0
            val pad = ink.optDouble("width", 2.5) * (if (ink.isNull("tip") && reach == 1.0) 0.5 else 0.85) * reach
            val a = Box.around(points)
            val list = array(points.map { pair(it.x - a.x + pad, it.y - a.y + pad) })
            val b = a.grown(pad)
            if (from != null) return Item(from.with { put("box", box(b.x, b.y, b.w, b.h)).put("points", list).put("ink", ink); if (widths != null) put("tiltWidths", array(widths.map(::short))) })
            return make(kind, b, ink) { put("points", list); if (widths != null) put("tiltWidths", array(widths.map(::short))) }
        }
    }
}

/** A smooth curve through the recorded points, addressed by the point a piece ends at. */
class Curve(private val pts: List<Pt>) {
    private val into = Array(pts.size) { Pt(0.0, 0.0) }
    private val out = Array(pts.size) { Pt(0.0, 0.0) }

    init {
        pts.forEachIndexed { i, q ->
            val p = pts[max(0, i - 1)]
            val r = pts[min(pts.size - 1, i + 1)]
            val (d, e) = dist(p, q) to dist(q, r)
            val u = if (d > 0) Pt((q.x - p.x) / d, (q.y - p.y) / d) else Pt(0.0, 0.0)
            val v = if (e > 0) Pt((r.x - q.x) / e, (r.y - q.y) / e) else u
            val turn = u.x * v.x + u.y * v.y
            // Corners of shapes stay sharp. Tight loops of fast handwriting are still rounded.
            if (d > 0 && e > 0 && (turn > 0.7 || turn > 0 && max(d, e) < 16)) {
                into[i] = Pt((u.x * e + v.x * d) / (d + e), (u.y * e + v.y * d) / (d + e))
                out[i] = into[i]
            } else {
                into[i] = if (d > 0) u else v
                out[i] = v
            }
        }
    }
    private fun controls(i: Int): Pair<Pt, Pt> {
        val (p, q) = pts[i - 1] to pts[i]
        val l = dist(p, q) / 3
        return Pt(p.x + out[i - 1].x * l, p.y + out[i - 1].y * l) to Pt(q.x - into[i].x * l, q.y - into[i].y * l)
    }
    fun at(i: Int, f: Double): Triple<Double, Double, Double> {
        val (p, q) = pts[i - 1] to pts[i]
        val (a, b) = controls(i)
        val g = 1 - f
        fun mix(p: Double, a: Double, b: Double, q: Double) = g * g * g * p + 3 * g * g * f * a + 3 * g * f * f * b + f * f * f * q
        fun slope(p: Double, a: Double, b: Double, q: Double) = g * g * (a - p) + 2 * g * f * (b - a) + f * f * (q - b)
        return Triple(mix(p.x, a.x, b.x, q.x), mix(p.y, a.y, b.y, q.y), atan2(slope(p.y, a.y, b.y, q.y), slope(p.x, a.x, b.x, q.x)))
    }
    fun pieces(i: Int): Int {
        val (u, v) = out[i - 1] to into[i]
        return ceil(abs(atan2(u.x * v.y - u.y * v.x, u.x * v.x + u.y * v.y)) / 0.14).toInt().coerceIn(1, 12)
    }
    fun trace(path: android.graphics.Path) {
        path.moveTo(pts[0].x.toFloat(), pts[0].y.toFloat())
        for (i in 1 until pts.size) {
            val (a, b) = controls(i)
            path.cubicTo(a.x.toFloat(), a.y.toFloat(), b.x.toFloat(), b.y.toFloat(), pts[i].x.toFloat(), pts[i].y.toFloat())
        }
    }
}

/** What the eraser leaves of a stroke or shape. */
fun fragments(whole: Item, point: Pt, radius: Double): List<Item> {
    val t = when (whole.kind) {
        "Rechteck", "Ellipse" -> {
            val (w, h) = whole.box.w to whole.box.h
            val p = if (whole.kind == "Rechteck") listOf(Pt(0.0, 0.0), Pt(w, 0.0), Pt(w, h), Pt(0.0, h), Pt(0.0, 0.0))
            else List(73) { Pt(w / 2 * (1 + cos(it % 72 / 36.0 * PI)), h / 2 * (1 + sin(it % 72 / 36.0 * PI))) }
            whole.edit { remove("fill"); put("kind", "Linie").put("points", array(p.map { pair(it.x, it.y) })) }
        }
        else -> whole
    }
    if (!(t.isStroke || t.kind == "Linie" || t.kind == "Pfeil") || t.points.size < 2) return emptyList()
    val samples = t.filtered
    // The visible width of every point is kept, also of nibs that follow the direction.
    val force = strokeWidths(t, samples) ?: t.widths
    val ink = t.ink.j.with { put("enabled", false); if (t.ink.nib == "fountain" || t.ink.nib == "brush") remove("nib") }
    fun world(p: Pt) = t.turn(Pt(t.box.x + p.x, t.box.y + p.y))
    class Piece(val start: Double) { val points = mutableListOf<Pt>(); val widths = mutableListOf<Double>() }
    val pieces = mutableListOf<Piece>()
    var piece: Piece? = null
    var way = 0.0
    fun close() { piece?.let { if (it.points.size > 1) pieces += it }; piece = null }
    for (i in 1 until samples.size) {
        val (a, b) = samples[i - 1] to samples[i]
        val (p, q) = world(a) to world(b)
        val (dx, dy) = q.x - p.x to q.y - p.y
        val (x, y) = p.x - point.x to p.y - point.y
        val l = dx * dx + dy * dy
        if (l < 1e-12) continue
        val r = radius + t.ink.width / 2 * t.breadth(i) * max(abs(t.sx), abs(t.sy))
        val length = dist(a, b)
        val begin = way
        way += length
        fun add(f: Double) {
            val at = piece ?: Piece(begin + length * f).also { piece = it }
            at.points += Pt(a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f)
            if (force != null) at.widths += force[i - 1] * (1 - f) + force[i] * f
        }
        val f = -(dx * x + dy * y) / l
        val half = sqrt(max(0.0, r * r - (x + dx * f).let { it * it } - (y + dy * f).let { it * it }) / l)
        val (lo, hi) = max(0.0, f - half) to min(1.0, f + half)
        if (piece == null && (lo >= hi || lo > 0)) add(0.0)
        if (lo >= hi) { add(1.0); continue }
        if (lo > 0) add(lo)
        close()
        if (hi < 1) { add(hi); add(1.0) }
    }
    close()
    val grain = t.j.optJSONArray("grain")?.let { Pt(it.optDouble(0), it.optDouble(1)) } ?: t.points[0]
    return pieces.map { part ->
        val from = t.j.with {
            remove("tiltWidths")
            put("id", newID())
            // Only the piece with the tip stays an arrow.
            if (t.kind == "Pfeil" && dist(part.points.last(), samples.last()) > 0) put("kind", "Linie")
            if (t.ink.tip != null) put("strokeStart", t.j.optDouble("strokeStart", 0.0) + part.start).put("strokeLength", t.j.optDouble("strokeLength", way))
        }
        val next = Item.path(t.kind, part.points.map { Pt(it.x + t.box.x, it.y + t.box.y) }, ink, part.widths.takeIf { force != null }, from)
        val c = next.box.middle
        val to = t.turn(c)
        val (x, y) = part.points[0].x - next.points[0].x to part.points[0].y - next.points[0].y
        next.moved(to.x - c.x, to.y - c.y).edit { put("grain", pair(grain.x - x, grain.y - y)) }
    }
}

/** The frame around selected objects, with grips. */
class Frame(items: List<Item>, zoom: Double) {
    enum class Grip { Move, Rotate, Corner, Edge }
    class Hold(val grip: Grip, val i: Int = 0)
    private val one = items.singleOrNull()
    val angle = one?.angle ?: 0.0
    val rect: Box
    val turn: Turn
    val corners: List<Pt>
    val knob: Pt
    /** Top, right, bottom, left. Only one object can be stretched. */
    val edges: List<Pt>

    init {
        val r = if (one != null) one.box.middle.let { m -> Box(m.x - one.box.w * abs(one.sx) / 2, m.y - one.box.h * abs(one.sy) / 2, one.box.w * abs(one.sx), one.box.h * abs(one.sy)) }
        else Box.hull(items) ?: Box(0.0, 0.0, 0.0, 0.0)
        val (px, py) = max(3 / zoom, (24 / zoom - r.w) / 2) to max(3 / zoom, (24 / zoom - r.h) / 2)
        rect = Box(r.x - px, r.y - py, r.w + 2 * px, r.h + 2 * py)
        val m = rect.middle
        val (co, si) = cos(angle) to sin(angle)
        turn = Turn(co, si, -si, co, m.x - co * m.x + si * m.y, m.y - si * m.x - co * m.y)
        corners = listOf(Pt(rect.x, rect.y), Pt(rect.r, rect.y), Pt(rect.r, rect.b), Pt(rect.x, rect.b))
        knob = Pt(m.x, rect.y - 34 / zoom)
        edges = if (one == null) emptyList() else listOf(Pt(m.x, rect.y), Pt(rect.r, m.y), Pt(m.x, rect.b), Pt(rect.x, m.y))
    }
    val text get() = one?.isText == true

    fun grip(point: Pt, zoom: Double): Hold? {
        val p = turn.back()(point)
        val reach = 24 / zoom
        if (dist(p, knob) <= reach) return Hold(Grip.Rotate)
        val inner = min(reach, max(10 / zoom, min(rect.w, rect.h) / 3))
        val e = edges.indices.minByOrNull { dist(p, edges[it]) }
        val i = corners.indices.minBy { dist(p, corners[it]) }
        val near = if (rect.has(p)) inner else reach
        if (e != null && dist(p, edges[e]) <= near && dist(p, edges[e]) < dist(p, corners[i])) return Hold(Grip.Edge, e)
        if (dist(p, corners[i]) <= near) return Hold(Grip.Corner, i)
        return if (rect.has(p)) Hold(Grip.Move) else null
    }
    fun target(t: Item, hold: Hold, a: Pt, b: Pt): Item = when (hold.grip) {
        Grip.Move -> t.moved(b.x - a.x, b.y - a.y)
        Grip.Rotate -> {
            val m = rect.middle
            var by = atan2(b.y - m.y, b.x - m.x) - atan2(a.y - m.y, a.x - m.x)
            // Upright and level positions hold a little.
            val step = PI / 12
            val near = Math.round((angle + by) / step) * step
            if (abs(angle + by - near) < 0.04) by = near - angle
            t.around(m, by)
        }
        Grip.Corner -> {
            val q = turn(corners[(hold.i + 2) % 4])
            val (dx, dy) = a.x - q.x to a.y - q.y
            t.around(q, 0.0, (((b.x - q.x) * dx + (b.y - q.y) * dy) / max(1e-4, dx * dx + dy * dy)).coerceIn(0.02, 50.0))
        }
        Grip.Edge -> if (text && hold.i == 1) {
            // The right side of a text sets its width, the text wraps anew.
            val (p, q) = turn.back().let { it(a) to it(b) }
            Texts.fitted(t.edit { put("textWidth", max(60.0, Math.round((t.textWidth ?: max(60.0, t.box.w)) + (q.x - p.x) / max(0.02, abs(t.sx))).toDouble())) })
        } else {
            val (p, q) = turn.back().let { it(a) to it(b) }
            val from = edges[(hold.i + 2) % 4]
            val m = rect.middle
            if (hold.i % 2 == 0) ((q.y - from.y) / (p.y - from.y)).coerceIn(0.02, 50.0).let { f -> turn(Pt(m.x, from.y + (m.y - from.y) * f)).let { c -> t.moved(c.x - m.x, c.y - m.y).edit { put("sy", t.sy * f) } } }
            else ((q.x - from.x) / (p.x - from.x)).coerceIn(0.02, 50.0).let { f -> turn(Pt(from.x + (m.x - from.x) * f, m.y)).let { c -> t.moved(c.x - m.x, c.y - m.y).edit { put("sx", t.sx * f) } } }
        }
    }
}

/** A page together with everything around it that this app does not know. */
class Page(val body: JSONObject) {
    val j: JSONObject = body.obj("page") ?: JSONObject()
    val id: String = j.optString("id").low()
    val name: String = j.text("name") ?: ""
    val paper: String = j.text("paper") ?: "Endlos"
    val grid: String = j.text("grid") ?: "Punkte"
    val tint = j.text("tint")
    val sheet = papers[paper]
    val count = if (sheet == null) 1 else j.optInt("sheets", 1).coerceAtLeast(1)
    val size = sheet?.let { Pt(it.x, it.y * count) }
    fun rect(i: Int) = sheet?.let { Box(0.0, i * it.y, it.x, it.y) } ?: area

    /**
     * Content stays where it is on its sheet. Null: something would end up beside the sheets, then nothing changes.
     * Endless paper keeps its number of sheets for the way back.
     */
    // shortcut: refuses where the other apps move content in, port NewPages.swift if that is wanted here.
    fun setPaper(next: String): Page? {
        if (paper == next) return this
        val format = papers[next] ?: return edit { put("paper", next) }
        // A heading may be wider than the new sheet.
        var list = items.map {
            if (it.role != "title" || it.bounds.r <= format.x + 0.5) it
            else Texts.fitted(it.edit { put("textWidth", max(70.0, format.x - max(0.0, it.box.x) - 40)) })
        }
        if (list.indices.any { list[it] !== items[it] }) list = Sheets.below(list)
        val height = format.y
        if (sheet != null && count > 1) {
            fun from(t: Item) = (t.bounds.middle.y / sheet.y).toInt().coerceIn(0, count - 1)
            val moved = list.map { t -> from(t).let { if (it == 0) t else t.moved(0.0, it * (height - sheet.y)) } }
            // Nothing may slide onto the sheet before or after its own.
            if (list.indices.any { i -> val n = from(list[i]); moved[i].bounds.let { n > 0 && it.y < n * height - 0.5 || n < count - 1 && it.b > (n + 1) * height + 0.5 } }) return null
            // A frame and what it shows go the same way.
            if (height != sheet.y && list.any { f -> f.kind == "Druckrahmen" && list.any { it.bounds.x < f.bounds.r && it.bounds.r > f.bounds.x && it.bounds.y < f.bounds.b && it.bounds.b > f.bounds.y && from(it) != from(f) } }) return null
            list = moved
        }
        val need = ceil(((list.maxOfOrNull { it.bounds.b } ?: 0.0) - 0.5) / height).toInt()
        val n = max(j.optInt("sheets", 1), need).coerceIn(1, 100)
        return edit { put("paper", next); if (n > 1) put("sheets", n) else remove("sheets") }.with(list).takeIf { it.onSheets }
    }
    val off: Set<String> = j.optJSONArray("off")?.strings().orEmpty().toSet()
    /** Written by a newer app, or work of a course: only to look at. */
    val readOnly: String? = when {
        body.optInt("v", 1) > newest -> "Diese Seite stammt aus einer neueren App und lässt sich hier nur ansehen."
        !j.isNull("assignment") || !j.isNull("course") -> "Aufgaben aus Kursen lassen sich hier nur ansehen."
        else -> null
    }
    /** From bottom to top. Null: layers only group objects. */
    val layers: List<JSONObject>? = j.optJSONArray("layers")?.objects()
    var items: List<Item> = emptyList()
        private set

    init { items = arranged(j.optJSONArray("items")?.objects().orEmpty().map(::Item), layers) { if (it.tape) null else it.layer } }
    /** Nothing lies beside the sheets. Endless paper has room for everything. */
    val onSheets get() = size == null || items.all { it.bounds.x >= -0.5 && it.bounds.y >= -0.5 && it.bounds.r <= size.x + 0.5 && it.bounds.b <= size.y + 0.5 }

    private constructor(body: JSONObject, items: List<Item>) : this(body.with { put("page", (body.obj("page") ?: JSONObject()).with { remove("items") }) }) {
        this.items = arranged(items, layers) { if (it.tape) null else it.layer }
    }
    fun style(layer: String) = layers?.firstOrNull { it.optString("name") == layer }
    /** Locked on its own or together with its layer. */
    fun fixed(t: Item) = t.locked || closed(t.layer)
    fun closed(layer: String) = style(layer)?.optBoolean("locked") == true
    fun opacity(layer: String) = style(layer)?.optDouble("opacity", 1.0)?.coerceIn(0.0, 1.0) ?: 1.0

    /** Objects of one layer. "above" are the layers that show only where this one has colour, they are part of its picture. */
    class Layer(val list: List<Item>, val opacity: Double = 1.0, val blend: String = "Normal", val fades: Boolean = false) {
        val above = mutableListOf<Layer>()
        val plain get() = !fades && above.isEmpty()
    }
    fun stack(list: List<Item>): List<Layer> {
        if (layers == null) return listOf(Layer(list))
        val groups = list.filterNot { it.tape }.groupBy { it.layer }.toMutableMap()
        val out = mutableListOf<Layer>()
        for (l in layers) {
            val name = l.optString("name")
            val blend = l.text("blend")?.takeIf { it in blends } ?: "Normal"
            // On its own a highlighter has nothing below it. A layer of highlighters darkens as a whole.
            val marks = blend == "Normal" && items.all { it.layer != name || it.kind == "Textmarker" }
            val layer = Layer(groups.remove(name).orEmpty(), opacity(name), if (marks) "Multiplizieren" else blend, opacity(name) < 1 || blend != "Normal")
            if (!l.optBoolean("clip") || out.isEmpty()) out += layer else if (layer.list.isNotEmpty()) out.last().above += layer
        }
        return out.filter { it.list.isNotEmpty() } + Layer(groups.values.flatten() + list.filter { it.tape })
    }
    fun shows(t: Item) = t.sound && (t.tape || t.layer !in off)
    fun with(items: List<Item>) = Page(body, items)
    fun edit(change: JSONObject.() -> Unit) = Page(body.with { put("page", this@Page.j.with(change)) }, items)
    fun json(): JSONObject = body.with { put("page", this@Page.j.with { put("items", array(items.map { it.j })) }) }.pageVersion()
    fun hit(p: Pt, tolerance: Double, accept: (Item) -> Boolean = { !fixed(it) }) = items.lastOrNull { shows(it) && accept(it) && it.touches(p, tolerance) }
    /** The part of the sheet that has to be seen when it is printed or shown as a small picture. */
    val area: Box
        get() = size?.let { Box(0.0, 0.0, it.x, it.y) } ?: Box.hull(items.filter { shows(it) && !it.hidden })
            ?.let { Box.around(listOf(Pt(0.0, 0.0), Pt(it.r + 24, it.b + 24), Pt(min(0.0, it.x - 24), min(0.0, it.y - 24)), Pt(700.0, 500.0))) } ?: Box(0.0, 0.0, 700.0, 500.0)
    val media: Set<String>
        get() {
            fun walk(list: List<JSONObject>): List<String> = list.flatMap { t ->
                listOfNotNull(t.text("asset"), t.text("recordingID")) + (t.obj("marks")?.let { m -> m.keys().asSequence().toList().flatMap { k -> walk(m.optJSONArray(k)?.objects().orEmpty()) } } ?: emptyList())
            }
            return walk(items.map { it.j }).filter { it.isNotEmpty() && it != "kurslink" && '/' !in it && !it.startsWith(".") }.toSet()
        }
}
