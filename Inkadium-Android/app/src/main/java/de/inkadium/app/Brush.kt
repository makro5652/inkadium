package de.inkadium.app

import android.graphics.Path
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin

/** The width at every point of a pen that follows pressure or direction, or null. */
fun strokeWidths(t: Item, pts: List<Pt>): DoubleArray? {
    if (t.kind != "Stift" || pts.size < 2) return null
    val nib = t.ink.nib
    val pressure = t.widths?.takeIf { it.size == pts.size }
    if (nib != "fountain" && nib != "brush") return pressure
    val way = DoubleArray(pts.size)
    for (i in 1 until pts.size) way[i] = way[i - 1] + dist(pts[i - 1], pts[i])
    val end = way.last()
    val taper = max(0.001, min(end * 0.35, t.ink.width * 2.5))
    val raw = DoubleArray(pts.size) { i ->
        val p = pts[max(0, i - 1)]
        val q = pts[min(pts.size - 1, i + 1)]
        val a = atan2(q.y - p.y, q.x - p.x)
        if (nib == "fountain") 0.5 + 0.78 * abs(sin(a - 0.42)) else 0.65 + 0.66 * abs(sin(a))
    }
    return DoubleArray(pts.size) { i ->
        val (from, to) = max(0, i - 3) to min(pts.size, i + 4)
        var sum = 0.0
        for (k in from until to) sum += raw[k]
        val factor = (pressure?.get(i) ?: 1.0) * sum / (to - from)
        if (nib == "fountain") factor else factor * (0.2 + 0.8 * sin(min(1.0, min(way[i], end - way[i]) / taper) * PI / 2))
    }
}
/** Everything that is more than a line of constant width. */
val Item.isBrush get() = kind == "Stift" && (ink.tip != null || ink.nib in setOf("pencil", "fountain", "brush") || widths != null)

/**
 * The filled shapes of a brush, relative to the box, with shapes and paper grain like in the Mac app.
 */
class BrushLook(val coats: List<Coat>, val grain: Double = 0.5, val mottle: Double = 0.0, val anchor: Pt = Pt(0.0, 0.0)) {
    /** Paper lets a coat through only in part, lifting takes colour away again. */
    class Coat(val alpha: Double, val path: Path, val white: Boolean = false, val paper: Double? = null, val lift: Boolean = false)
    private class Dot(val x: Double, val y: Double, val angle: Double, val r: Double, val way: Double)

    companion object {
        private val apart = setOf("Perlen", "Striche", "Kreuze", "Sterne", "Sprühfarbe", "Schraffur")
        fun of(t: Item): BrushLook = (t.look as? BrushLook) ?: build(t).also { t.look = it }

        private fun pen(t: Item): List<Dot> {
            val pts = t.filtered
            if (pts.isEmpty()) return emptyList()
            val widths = strokeWidths(t, pts)
            fun r(i: Int) = t.ink.width / 2 * (widths?.get(i) ?: 1.0)
            val out = mutableListOf(Dot(pts[0].x, pts[0].y, 0.0, r(0), 0.0))
            val curve = Curve(pts)
            for (i in 1 until pts.size) {
                if (dist(pts[i], pts[i - 1]) == 0.0) continue
                val n = curve.pieces(i)
                for (k in 1..n) {
                    val f = k / n.toDouble()
                    val (x, y, a) = curve.at(i, f)
                    out += Dot(x, y, a, r(i - 1) * (1 - f) + r(i) * f, 0.0)
                }
            }
            return out
        }
        private fun samples(t: Item): List<Dot> {
            val pts = t.filtered
            if (pts.isEmpty()) return emptyList()
            val w = max(0.001, t.ink.width)
            val way = DoubleArray(pts.size)
            for (i in 1 until pts.size) way[i] = way[i - 1] + dist(pts[i - 1], pts[i])
            val length = way.last()
            if (length < 0.00001) return listOf(Dot(pts[0].x, pts[0].y, 0.0, w / 2, 0.0))
            val offset = t.j.optDouble("strokeStart", 0.0)
            val total = max(t.j.optDouble("strokeLength", 0.0), offset + length)
            val step = max(max(w * max(0.05, t.ink.j.optDouble("spacing", 0.17)), 0.24), total / 4096)
            val eps = step * 0.0001
            val stops = mutableListOf<Double>()
            if (t.ink.tip in apart) {
                var n = ceil((offset - eps) / step)
                while (n * step <= offset + length + eps) stops += (n++ * step - offset).coerceIn(0.0, length)
            } else {
                stops += 0.0
                var n = floor((offset + eps) / step) + 1
                while (n * step < offset + length - eps) stops += n++ * step - offset
                stops += length
            }
            val taper = max(0.001, min(total * 0.36, w * 3))
            val curve = Curve(pts)
            var i = 1
            return stops.map { d ->
                while (i + 1 < pts.size && (way[i] < d || way[i] == way[i - 1])) i++
                val f = ((d - way[i - 1]) / max(0.000001, way[i] - way[i - 1])).coerceIn(0.0, 1.0)
                val (x, y, a) = curve.at(i, f)
                val force = t.widths?.let { it[i - 1] * (1 - f) + it[i] * f } ?: 1.0
                val edge = (min(offset + d, total - offset - d) / taper).coerceIn(0.0, 1.0)
                Dot(x, y, a, w / 2 * force.coerceIn(0.05, 1.5) * max(0.05, 1 - (1 - edge) * t.ink.j.optDouble("taper", 0.0)), offset + d)
            }
        }
        private fun disk(p: Path, x: Double, y: Double, r: Double) = p.addCircle(x.toFloat(), y.toFloat(), r.toFloat(), Path.Direction.CW)
        private fun shape(p: Path, vararg q: Pt) {
            // One direction for all pieces, so that overlapping ones do not cut holes into each other.
            var area = 0.0
            for (i in q.indices) q[(i + 1) % q.size].let { area += q[i].x * it.y - it.x * q[i].y }
            val list = if (area < 0) q.reversedArray() else q
            list.forEachIndexed { i, a -> if (i == 0) p.moveTo(a.x.toFloat(), a.y.toFloat()) else p.lineTo(a.x.toFloat(), a.y.toFloat()) }
            p.close()
        }
        /** A band of changing width with round joints. */
        private fun band(p: Path, dots: List<Dot>) {
            var a: Dot? = null
            var before = Double.NaN
            for (d in dots) {
                val o = a
                if (o == null) { a = d; disk(p, d.x, d.y, d.r); continue }
                if (hypot(d.x - o.x, d.y - o.y) < 0.0001) continue
                val angle = atan2(d.y - o.y, d.x - o.x)
                val (nx, ny) = sin(angle) to -cos(angle)
                shape(p, Pt(o.x + nx * o.r, o.y + ny * o.r), Pt(d.x + nx * d.r, d.y + ny * d.r), Pt(d.x - nx * d.r, d.y - ny * d.r), Pt(o.x - nx * o.r, o.y - ny * o.r))
                // The gap at the outside of a turn.
                if (!before.isNaN() && abs(angle - before) > 0.02) disk(p, o.x, o.y, o.r)
                before = angle
                a = d
            }
            a?.let { disk(p, it.x, it.y, it.r) }
        }
        private fun build(t: Item): BrushLook {
            val tip = t.ink.tip
            val dots = if (tip == null) pen(t) else samples(t)
            fun one(alpha: Double = 1.0, make: (Path) -> Unit) = Coat(alpha, Path().apply(make))
            fun scaled(f: Double) = dots.map { Dot(it.x, it.y, it.angle, it.r * f, it.way) }
            fun Dot.at(along: Double, across: Double) = Pt(x + r * (along * cos(angle) - across * sin(angle)), y + r * (along * sin(angle) + across * cos(angle)))
            fun lane(across: (Dot) -> Double, width: Double) = dots.map { d -> d.at(0.0, across(d)).let { Dot(it.x, it.y, d.angle, d.r * width, d.way) } }
            val w = max(0.01, t.ink.width)
            fun coat(f: Double, alpha: Double, paper: Double? = null, lift: Boolean = false) = Coat(alpha, Path().also { band(it, scaled(f)) }, paper = paper, lift = lift)
            val more = 1.35 - 0.6 * t.ink.texture
            val at = t.j.optJSONArray("grain")?.let { Pt(it.optDouble(0), it.optDouble(1)) } ?: t.points.firstOrNull() ?: Pt(0.0, 0.0)
            return BrushLook(when (tip) {
                null -> if (t.ink.nib == "pencil") listOf(coat(1.12, 0.62, 0.55), coat(0.74, 0.8, 0.8)) else listOf(one { band(it, dots) })
                "Kreide" -> listOf(coat(1.0, 1.0, 0.26 * more), coat(0.88, 1.0, 0.52 * more), coat(0.7, 1.0, 0.72 * more))
                "Kohle" -> listOf(coat(0.94, 0.42, 0.85), coat(1.0, 0.85, 0.2 * more), coat(0.8, 0.85, 0.4 * more), coat(0.52, 0.85, 0.58 * more))
                // Pigment gathers at the rim, so the inside is thinned step by step.
                "Lasur" -> listOf(coat(1.0, 1.0)) + (1..8).map { coat(1 - it * 0.045, 0.075, lift = true) }
                "Airbrush" -> listOf(1.0 to 0.12, 0.8 to 0.16, 0.6 to 0.2, 0.4 to 0.25, 0.2 to 0.3).map { (f, a) -> one(a) { band(it, scaled(f)) } }
                "Licht" -> listOf(1.0 to 0.16, 0.7 to 0.25, 0.38 to 0.85).map { (f, a) -> one(a) { band(it, scaled(f)) } } + Coat(1.0, Path().also { band(it, scaled(0.17)) }, true)
                "Bandzug" -> listOf(one { p ->
                    var o: Pair<Pt, Pt>? = null
                    for (d in dots) {
                        val n = Pt(d.x + 0.8 * d.r, d.y - 0.52 * d.r) to Pt(d.x - 0.8 * d.r, d.y + 0.52 * d.r)
                        o?.let { shape(p, it.first, n.first, n.second, it.second) }
                        o = n
                    }
                    band(p, dots.map { Dot(it.x, it.y, it.angle, it.r * 0.07, it.way) })
                })
                "Doppelspur" -> listOf(one { band(it, lane({ -0.58 }, 0.19)); band(it, lane({ 0.58 }, 0.19)) })
                "Welle" -> listOf(one { band(it, lane({ d -> 0.62 * sin(d.way / w * 3) }, 0.15)) })
                "Borsten" -> listOf(one(0.45) { band(it, scaled(0.86)) }, one(0.6) { p -> for (k in 0 until 9) band(p, lane({ (k - 4) * 0.215 }, 0.06)) })
                "Sprühfarbe" -> listOf(one(0.7) { p ->
                    dots.forEachIndexed { n, d ->
                        val random = java.util.Random(n * 7919L)
                        repeat(16) {
                            val (far, a) = random.nextDouble().pow(0.72) to random.nextDouble() * 2 * PI
                            d.at(far * cos(a), far * sin(a)).let { disk(p, it.x, it.y, max(0.22, d.r * (0.014 + 0.05 * random.nextDouble().pow(4)))) }
                        }
                    }
                })
                "Perlen" -> listOf(one { p -> dots.forEach { disk(p, it.x, it.y, it.r * 0.72) } })
                "Sterne" -> listOf(one { p -> dots.forEach { d -> shape(p, *Array(10) { j -> (j * PI / 5 - PI / 2).let { a -> (d.r * if (j % 2 == 1) 0.43 else 1.0).let { Pt(d.x + cos(a) * it, d.y + sin(a) * it) } } }) } })
                "Kreuze", "Striche", "Schraffur" -> listOf(one { p ->
                    for (d in dots) for (a in when (tip) { "Kreuze" -> listOf(0.785, -0.785); "Schraffur" -> listOf(-1.12); else -> listOf(0.0) }) {
                        val (u, v) = cos(a) * 0.86 to sin(a) * 0.86
                        val b = if (tip == "Schraffur") 0.12 else 0.23
                        shape(p, d.at(u - v * b, v + u * b), d.at(u + v * b, v - u * b), d.at(-u + v * b, -v - u * b), d.at(-u - v * b, -v + u * b))
                    }
                })
                // "Tusche", and what a newer app may bring.
                else -> listOf(one { band(it, dots.map { d -> Dot(d.x, d.y, d.angle, d.r * (0.33 + 0.67 * abs(sin(d.angle - 0.35))), d.way) }) })
            }, if (tip == null) 0.3125 else 0.5, if (tip == "Lasur") t.ink.texture else 0.0, at)
        }
    }
}

/** Paper grain, the same numbers as BrushTexture.swift. Worked out once and shared by all strokes. */
object Grain {
    private const val SIDE = 256
    private class Random(var state: ULong) {
        fun next(): Double {
            state = state * 6364136223846793005uL + 1442695040888963407uL
            return (state shr 40).toDouble() / 16777216
        }
    }
    private fun field(octaves: List<Pair<Int, Double>>, start: ULong): FloatArray {
        val random = Random(start)
        val sum = DoubleArray(SIDE * SIDE)
        for ((cells, weight) in octaves) {
            val grid = DoubleArray(cells * cells) { random.next() }
            val f = cells / SIDE.toDouble()
            var at = 0
            for (y in 0 until SIDE) for (x in 0 until SIDE) {
                val (i, j) = (x * f).toInt() to (y * f).toInt()
                val (a, b) = x * f - i to y * f - j
                val (s, t) = a * a * (3 - 2 * a) to b * b * (3 - 2 * b)
                val (k, l) = (i + 1) % cells to (j + 1) % cells
                val top = grid[j * cells + i] * (1 - s) + grid[j * cells + k] * s
                val under = grid[l * cells + i] * (1 - s) + grid[l * cells + k] * s
                sum[at++] += weight * (top * (1 - t) + under * t)
            }
        }
        // Even distribution: a threshold of 0.4 covers exactly 40 percent of the area.
        val out = FloatArray(sum.size)
        sum.indices.sortedBy { sum[it] }.forEachIndexed { rank, i -> out[i] = rank / sum.size.toFloat() }
        return out
    }
    private val tooth by lazy { field(listOf(256 to 0.3, 128 to 0.45, 32 to 0.25), 7uL) }
    private val cloud by lazy { field(listOf(8 to 0.4, 20 to 0.3, 64 to 0.2, 256 to 0.1), 11uL) }
    private val known = HashMap<String, android.graphics.Bitmap>()
    private fun tile(key: String, alpha: (Int) -> Double) = synchronized(known) {
        known.getOrPut(key) { android.graphics.Bitmap.createBitmap(IntArray(SIDE * SIDE) { ((alpha(it).coerceIn(0.0, 1.0) * 255).toInt() shl 24) }, SIDE, SIDE, android.graphics.Bitmap.Config.ARGB_8888).apply { setHasMipMap(true) } }
    }
    /** Paper that takes colour on the given share of its surface. */
    fun paper(share: Double) = Math.round(share.coerceIn(0.0, 1.0) * 40).let { step -> tile("p$step") { (step / 40.0 * 1.16 - 0.08 - tooth[it]) / 0.16 + 0.5 } }
    /** Pigment that dried unevenly. */
    fun pigment(strength: Double) = Math.round(strength.coerceIn(0.0, 1.0) * 20).let { step -> tile("w$step") { 1 - step / 20.0 * 0.62 * cloud[it] } }
}
