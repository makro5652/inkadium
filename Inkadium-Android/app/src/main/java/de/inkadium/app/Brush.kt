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

// Brush variants: nib "studio.<name>" on top of a known tip, as in BrushLibrary.swift. Unknown names draw the tip.
private val variants = mapOf(
    "bleistift6b" to "Kohle", "buntstift" to "Kreide", "kohleweich" to "Kohle", "roetel" to "Kreide", "tuschpinsel" to "Tusche", "gelstift" to "Tusche",
    "spitzfeder" to "Bandzug", "trockenpinsel" to "Borsten", "gouache" to "Borsten", "oel" to "Borsten", "aquarellnass" to "Lasur", "pastell" to "Kreide",
    "schwamm" to "Sprühfarbe", "farbspritzer" to "Sprühfarbe", "rauch" to "Airbrush", "halbton" to "Sprühfarbe", "neon" to "Licht", "glitzer" to "Sterne",
    "kreuzschraffur" to "Schraffur", "blaetter" to "Sterne", "gras" to "Schraffur", "kontur" to "Doppelspur",
)
/** The name of the variant, or else of the tip. */
val Ink.brush: String? get() = nib?.removePrefix("studio.")?.takeIf { nib == "studio.$it" && tip != null && variants[it] == tip } ?: tip

/** The random numbers of one stamp, see Grain in Brushes.swift. */
private class Dice(index: Int) {
    private var state = (index.toLong().toULong() + 1uL) * 0x9E3779B97F4A7C15uL
    init {
        state = (state xor (state shr 30)) * 0xBF58476D1CE4E5B9uL
        state = state xor (state shr 27)
    }
    fun next(): Double {
        state = state * 6364136223846793005uL + 1442695040888963407uL
        return (state shr 40).toDouble() / 16777216
    }
}
/** Smooth random curve, the same for every piece of a stroke. */
private fun noise(x: Double, lane: Int): Double {
    val i = floor(x).toInt()
    val s = (x - i).let { it * it * (3 - 2 * it) }
    return Dice(i * 8191 + lane * 131).next() * (1 - s) + Dice((i + 1) * 8191 + lane * 131).next() * s
}

/**
 * The filled shapes of a brush, relative to the box, with shapes and paper grain like in the Mac app.
 */
class BrushLook(val coats: List<Coat>, val grain: Double = 0.5, val mottle: Double = 0.0, val anchor: Pt = Pt(0.0, 0.0), val paper: String = "fine", val blotch: Double = 0.625) {
    /** Paper lets a coat through only in part, lifting takes colour away again. */
    class Coat(val alpha: Double, val path: Path, val white: Boolean = false, val paper: Double? = null, val lift: Boolean = false, val tone: Double = 0.0)
    private class Dot(val x: Double, val y: Double, val angle: Double, val r: Double, val way: Double, val index: Int = 0, val edge: Boolean = false, val turn: Double = 0.0)

    companion object {
        private val apart = setOf("Perlen", "Striche", "Kreuze", "Sterne", "Sprühfarbe", "Schraffur", "schwamm", "farbspritzer", "glitzer", "kreuzschraffur", "gras")
        private val turning = setOf("Striche", "Sterne", "Kreuze", "Schraffur", "glitzer", "kreuzschraffur", "blaetter", "gras")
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
            val stops = mutableListOf<Pair<Double, Int>>()
            val single = t.ink.brush in apart
            if (single) {
                var n = ceil((offset - eps) / step)
                while (n * step <= offset + length + eps) { stops += (n * step - offset).coerceIn(0.0, length) to n.toInt(); n++ }
            } else {
                var n = floor((offset + eps) / step)
                stops += 0.0 to n++.toInt()
                while (n * step < offset + length - eps) { stops += n * step - offset to n.toInt(); n++ }
                stops += length to n.toInt()
            }
            val taper = max(0.001, min(total * 0.36, w * 3))
            val curve = Curve(pts)
            var i = 1
            return stops.map { (d, n) ->
                while (i + 1 < pts.size && (way[i] < d || way[i] == way[i - 1])) i++
                val f = ((d - way[i - 1]) / max(0.000001, way[i] - way[i - 1])).coerceIn(0.0, 1.0)
                val (x, y, a) = curve.at(i, f)
                val force = t.widths?.let { it[i - 1] * (1 - f) + it[i] * f } ?: 1.0
                val edge = (min(offset + d, total - offset - d) / taper).coerceIn(0.0, 1.0)
                Dot(x, y, a, w / 2 * force.coerceIn(0.05, 1.5 * (1 + 3 * t.ink.tilt)) * max(0.05, 1 - (1 - edge) * t.ink.j.optDouble("taper", 0.0)), offset + d, n, !single && abs(n * step - offset - d) > eps * 2)
            }
        }
        // shortcut: the colour does not vary (hueJitter), that needs coats for every shade as in Brushes.swift.
        private fun varied(t: Item, dots: List<Dot>): List<Dot> {
            val (scatter, size, angle) = listOf("scatter", "sizeJitter", "angleJitter").map { t.ink.j.optDouble(it, 0.0) }
            return if (scatter == 0.0 && size == 0.0 && angle == 0.0) dots else dots.map { d ->
                val dice = Dice(d.index * 7919 + 524287)
                val (across, along) = dice.next() * 2 - 1 to dice.next() * 2 - 1
                val (small, turn) = dice.next() to dice.next() * 2 - 1
                val (x, y) = along * 0.35 * scatter * d.r to across * 1.2 * scatter * d.r
                val by = if (t.ink.brush in turning) turn * PI * angle else 0.0
                Dot(d.x + x * cos(d.angle) - y * sin(d.angle), d.y + x * sin(d.angle) + y * cos(d.angle), d.angle + by, d.r * (1 - 0.8 * small * size), d.way, d.index, d.edge, by)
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
            val stamps = if (tip == null) dots else varied(t, dots)
            fun one(alpha: Double = 1.0, paper: Double? = null, tone: Double = 0.0, lift: Boolean = false, white: Boolean = false, make: (Path) -> Unit) = Coat(alpha, Path().apply(make), white, paper, lift, tone)
            fun scaled(f: Double) = dots.map { Dot(it.x, it.y, it.angle, it.r * f, it.way) }
            fun Dot.at(along: Double, across: Double) = Pt(x + r * (along * cos(angle) - across * sin(angle)), y + r * (along * sin(angle) + across * cos(angle)))
            fun lane(across: (Dot) -> Double, width: Double) = dots.map { d -> d.at(0.0, across(d)).let { Dot(it.x, it.y, d.angle, d.r * width, d.way) } }
            val w = max(0.01, t.ink.width)
            fun coat(f: Double, alpha: Double, paper: Double? = null, lift: Boolean = false) = Coat(alpha, Path().also { band(it, scaled(f)) }, paper = paper, lift = lift)
            fun Dot.drift(f: Double, lane: Int) = noise(way / w * f, lane)
            fun hair(p: Path, across: (Dot) -> Double, width: (Dot) -> Double) = band(p, dots.map { d -> d.at(0.0, across(d)).let { Dot(it.x, it.y, d.angle, d.r * max(0.0, width(d)), d.way) } })
            /** Hairs side by side, those of one coat. Each has its own width, zero where it has run dry. */
            fun hairs(p: Path, n: Int, spread: Double, wander: Double, mine: (Int) -> Boolean = { true }, width: (Dot, Int) -> Double) {
                for (i in 0 until n) if (mine(i)) hair(p, { (i / (n - 1.0) * 2 - 1) * spread + (it.drift(0.4, i + 40) - 0.5) * wander }, { width(it, i) })
            }
            /** Coats that are filled together, stamp by stamp. */
            fun stamped(vararg coats: Coat, fill: (List<Path>, Dot, Dice) -> Unit) = coats.toList().also { l -> val paths = l.map { it.path }; for (d in stamps) fill(paths, d, Dice(d.index)) }
            fun empty(alpha: Double = 1.0, paper: Double? = null, tone: Double = 0.0, lift: Boolean = false) = one(alpha, paper, tone, lift) {}
            // shortcut: steps of colour instead of soft dabs, as for the airbrush. Use radial gradients if the steps are seen.
            fun soft(strength: Double, width: Double = 1.0) = listOf(1.0, 0.8, 0.6, 0.4).map { f -> one(strength) { band(it, scaled(f * width)) } }
            val more = 1.35 - 0.6 * t.ink.texture
            val at = t.j.optJSONArray("grain")?.let { Pt(it.optDouble(0), it.optDouble(1)) } ?: t.points.firstOrNull() ?: Pt(0.0, 0.0)
            val brush = t.ink.brush
            return BrushLook(when (brush) {
                null -> if (t.ink.nib == "pencil") listOf(coat(1.12, 0.62, 0.55), coat(0.74, 0.8, 0.8)) else listOf(one { band(it, dots) })
                "Kreide" -> listOf(coat(1.0, 1.0, 0.26 * more), coat(0.88, 1.0, 0.52 * more), coat(0.7, 1.0, 0.72 * more))
                "Kohle" -> listOf(coat(0.94, 0.42, 0.85), coat(1.0, 0.85, 0.2 * more), coat(0.8, 0.85, 0.4 * more), coat(0.52, 0.85, 0.58 * more))
                // Pigment gathers at the rim, so the inside is thinned step by step.
                "Lasur" -> listOf(coat(1.0, 1.0)) + (1..8).map { coat(1 - it * 0.045, 0.075, lift = true) }
                "Airbrush" -> listOf(1.0 to 0.12, 0.8 to 0.16, 0.6 to 0.2, 0.4 to 0.25, 0.2 to 0.3).map { (f, a) -> one(a) { band(it, stamps.map { d -> Dot(d.x, d.y, d.angle, d.r * f, d.way) }) } }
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
                    stamps.forEachIndexed { n, d ->
                        val random = java.util.Random(n * 7919L)
                        repeat(16) {
                            val (far, a) = random.nextDouble().pow(0.72) to random.nextDouble() * 2 * PI
                            d.at(far * cos(a), far * sin(a)).let { disk(p, it.x, it.y, max(0.22, d.r * (0.014 + 0.05 * random.nextDouble().pow(4)))) }
                        }
                    }
                })
                "Perlen" -> listOf(one { p -> stamps.forEach { disk(p, it.x, it.y, it.r * 0.72) } })
                "Sterne" -> listOf(one { p -> stamps.forEach { d -> shape(p, *Array(10) { j -> (j * PI / 5 - PI / 2 + d.turn).let { a -> (d.r * if (j % 2 == 1) 0.43 else 1.0).let { Pt(d.x + cos(a) * it, d.y + sin(a) * it) } } }) } })
                "Kreuze", "Striche", "Schraffur" -> listOf(one { p ->
                    for (d in stamps) for (a in when (tip) { "Kreuze" -> listOf(0.785, -0.785); "Schraffur" -> listOf(-1.12); else -> listOf(0.0) }) {
                        val (u, v) = cos(a) * 0.86 to sin(a) * 0.86
                        val b = if (tip == "Schraffur") 0.12 else 0.23
                        shape(p, d.at(u - v * b, v + u * b), d.at(u + v * b, v - u * b), d.at(-u + v * b, -v - u * b), d.at(-u - v * b, -v + u * b))
                    }
                })
                "bleistift6b" -> listOf(coat(0.9, 0.28), coat(1.0, 0.55, 0.42 * more), coat(0.66, 0.65, 0.6 * more))
                "buntstift" -> listOf(coat(0.97, 0.3), coat(1.0, 0.55, 0.5 * more), one(0.85, 0.66 * more) { p -> hairs(p, 6, 0.8, 0.2) { d, i -> 0.05 + 0.16 * d.drift(0.5, i) } })
                "kohleweich" -> soft(0.1) + coat(0.98, 0.5, 0.5 * more) + coat(0.78, 0.85, 0.36 * more)
                "roetel" -> listOf(0.42, 0.6, 0.78).mapIndexed { k, s -> one(0.9, s * more) { p -> hairs(p, 9, 0.9, 0.05, { it * 4 % 3 == k }) { d, i -> 0.06 + 0.1 * d.drift(0.3, i) } } }
                "tuschpinsel" -> {
                    // Pressure counts twice. The further the way, the more hairs leave gaps.
                    fun wide(d: Dot) = max(0.05, d.r * 2 / w).pow(0.45)
                    listOf(one { p -> hair(p, { 0.0 }, ::wide) }, one(0.92, lift = true) { p ->
                        for (i in 0 until 9) hair(p, { wide(it) * ((i - 4) * 0.2 + (it.drift(0.5, i + 40) - 0.5) * 0.14) }, { wide(it) * ((it.drift(0.28, i) + min(0.5, it.way / w * 0.016) - 0.78) * 0.28).coerceIn(0.0, 0.075) })
                    })
                }
                "gelstift" -> {
                    val wet = dots.map { Dot(it.x, it.y, it.angle, it.r * (0.92 + 0.1 * it.drift(0.5, 1)), it.way) }
                    // The gloss always lies towards the top left.
                    listOf(one(tone = -0.35) { band(it, wet) }, one { p -> band(p, wet.map { Dot(it.x, it.y, it.angle, it.r * 0.76, it.way) }) },
                        one(0.6, white = true) { p -> band(p, wet.map { Dot(it.x - it.r * 0.25, it.y - it.r * 0.3, it.angle, it.r * (0.08 + 0.12 * it.drift(0.9, 2)), it.way) }) })
                }
                "spitzfeder" -> listOf(one { p -> hair(p, { 0.0 }, { 0.1 + 0.9 * (if (dots.size == 1) 0.5 else max(0.0, sin(it.angle))).pow(1.25) }) })
                "trockenpinsel" -> listOf(0.7 to 0.6, 0.95 to 0.8).mapIndexed { k, (a, s) -> one(a, s * more) { p -> hairs(p, 18, 0.96, 0.1, { it * 5 % 2 == k }) { d, i ->
                    val wet = noise(d.way / w * 0.7 + i * 7.3, i) * 1.7 - 0.25 - t.ink.texture * 0.5 - min(0.25, d.way / w * 0.008)
                    (0.035 + 0.05 * noise(i * 3.7, 77)) * (wet * 3).coerceIn(if (d.way == 0.0) 0.5 else 0.0, 1.0)
                } } }
                "gouache" -> listOf(one { p ->
                    hair(p, { 0.0 }, { 0.88 + 0.06 * it.drift(1.1, 90) })
                    for (i in 0..1) hair(p, { i * 1.6 - 0.8 }, { 0.08 + 0.13 * it.drift(1.9, 80 + i) })
                }) + listOf(0.55 to 0.22, 0.5 to -0.2).mapIndexed { k, (a, tone) -> one(a, tone = tone) { p -> hairs(p, 9, 0.76, 0.12, { it % 2 == k }) { d, i -> 0.13 * (d.drift(0.22, i) * 1.8 - 0.55).coerceIn(0.0, 1.0) } } }
                "oel" -> {
                    // Ridges of thick paint: every furrow has a lit edge beside it.
                    fun place(d: Dot, i: Int) = (i - 3) * 0.27 + (d.drift(0.45, i + 40) - 0.5) * 0.22
                    fun deep(d: Dot, i: Int) = 0.018 + 0.075 * d.drift(0.5, i)
                    listOf(one { p -> hair(p, { 0.0 }, { 0.9 }); for (i in 0..6) hair(p, { (i - 3) * 0.31 }, { 0.03 + 0.06 * it.drift(0.6, i + 20) }) },
                        one(0.6, tone = -0.42) { p -> for (i in 0..6) hair(p, { place(it, i) }, { deep(it, i) }) },
                        one(0.7, tone = 0.5) { p -> for (i in 0..6) hair(p, { place(it, i) - deep(it, i) - 0.035 }, { 0.012 + 0.05 * it.drift(0.7, i + 10) }) })
                }
                "aquarellnass" -> soft(0.05, 1.25) + listOf(1.0 to 1.0, 0.95 to 0.15, 0.87 to 0.14, 0.74 to 0.13).map { (f, a) -> one(a, lift = f < 1) { p ->
                    hair(p, { (it.drift(0.5, 3) - 0.5) * 0.3 }, { f * (0.72 + 0.34 * it.drift(1.3, 1)) })
                    if (f == 1.0) for (d in dots) if (d.index % 11 == 3 && !d.edge) Dice(d.index).run {
                        val side = if (next() < 0.5) -1 else 1
                        d.at(next() - 0.5, side * (1.05 + 0.3 * next())).let { disk(p, it.x, it.y, d.r * (0.02 + 0.07 * next())) }
                    }
                } }
                "pastell" -> soft(0.11) + coat(1.0, 0.85, 0.72 * more) + coat(0.82, 0.9, 0.52 * more) + one(0.75, 0.26 * more, 0.38) { band(it, scaled(0.9)) }
                // Patches of foam, then pores that stay open.
                "schwamm" -> stamped(empty(paper = 0.62 * more), empty(0.9, lift = true)) { p, d, dice ->
                    for (k in 0 until 16) {
                        val (far, a) = kotlin.math.sqrt(dice.next()) * (if (k < 7) 0.7 else 0.9) to dice.next() * 2 * PI
                        val size = dice.next()
                        d.at(far * cos(a), far * sin(a)).let { disk(p[if (k < 7) 0 else 1], it.x, it.y, d.r * if (k < 7) 0.18 + 0.2 * size else 0.03 + 0.12 * size * size) }
                    }
                }
                "farbspritzer" -> stamped(empty()) { p, d, dice ->
                    repeat(9) {
                        val (far, a) = dice.next().pow(0.7) * 1.35 to dice.next() * 2 * PI
                        val size = 0.025 + 0.24 * dice.next().pow(5)
                        val q = d.at(far * cos(a), far * sin(a))
                        disk(p[0], q.x, q.y, d.r * size)
                        // Fast drops leave a tail that points outwards.
                        if (dice.next() < 0.4) {
                            val long = d.r * size * (1.6 + 2.2 * dice.next())
                            val (u, v) = cos(a + d.angle) to sin(a + d.angle)
                            val half = d.r * size * 0.9
                            shape(p[0], Pt(q.x - v * half, q.y + u * half), Pt(q.x + v * half, q.y - u * half), Pt(q.x + u * long, q.y + v * long))
                        }
                    }
                }
                "rauch" -> listOf(1.0, 0.8, 0.6, 0.4).map { f -> one(0.14) { p -> for (d in stamps) Dice(d.index).run {
                    val (far, a) = next() * 0.6 to next() * 2 * PI
                    disk(p, d.x + far * d.r * cos(a), d.y + far * d.r * sin(a), d.r * (0.3 + 0.55 * next()) * f)
                } } }
                "halbton" -> listOf(1.0 to 0.16, 0.8 to 0.36, 0.5 to 0.62).map { (f, s) -> coat(f, 1.0, s * more) }
                "neon" -> soft(0.13, 1.25) + listOf(0.23 to 0.0, 0.1 to 0.8).map { (f, tone) -> one(tone = tone) { p -> for (side in listOf(-0.46, 0.46)) band(p, lane({ side }, f)) } }
                "glitzer" -> stamped(empty(), empty(tone = 0.6)) { p, d, dice ->
                    for (k in 0 until 5) {
                        val c = d.at((dice.next() - 0.5) * 1.3, (dice.next() - 0.5) * 1.9)
                        val size = d.r * if (k == 0) 0.35 + 0.45 * dice.next() else 0.04 + 0.16 * dice.next().pow(2)
                        val turn = d.turn + (dice.next() - 0.5) * 0.3
                        for (layer in 0..if (k == 0) 1 else 0) shape(p[layer], *Array(8) { j ->
                            val far = size * (if (layer == 1) 0.5 else 1.0) * if (j % 2 == 1) 0.17 else if (j % 4 == 0) 0.72 else 1.0
                            Pt(c.x + cos(j * PI / 4 + turn) * far, c.y + sin(j * PI / 4 + turn) * far)
                        })
                    }
                }
                "kreuzschraffur" -> stamped(empty()) { p, d, dice ->
                    for (side in listOf(-1, 1)) {
                        val a = side * 0.9 + (dice.next() - 0.5) * 0.14
                        val (front, back) = 0.72 + 0.28 * dice.next() to 0.72 + 0.28 * dice.next()
                        val (u, v) = cos(a) to sin(a)
                        fun at(along: Double, across: Double) = d.at(u * along - v * across, v * along + u * across)
                        shape(p[0], at(front, 0.02), at(front, -0.02), at(-back * 0.3, -0.055), at(-back, -0.02), at(-back, 0.02), at(-back * 0.3, 0.055))
                    }
                }
                "blaetter" -> stamped(one { band(it, scaled(0.05)) }, empty(tone = 0.5)) { p, d, dice ->
                    if (d.index % 4 != 0 || d.edge) return@stamped
                    val side = if (d.index % 8 == 0) 1 else -1
                    val a = d.angle + side * (0.75 + 0.3 * dice.next())
                    val long = d.r * (0.85 + 0.35 * dice.next())
                    fun leaf(layer: Int, from: Double, to: Double, wide: Double) = shape(p[layer], *Array(16) { k ->
                        // Widest before the middle, pointed at the end, slightly bent.
                        val f = (if (k <= 8) k else 16 - k) / 8.0
                        val b = (if (k <= 8) 1 else -1) * wide * sin(PI * f.pow(0.75)) * (1 - 0.25 * f) + side * 0.12 * f * f
                        val l = from + (to - from) * f
                        Pt(d.x + long * (l * cos(a) - b * sin(a)), d.y + long * (l * sin(a) + b * cos(a)))
                    })
                    leaf(0, 0.06, 1.0, 0.24)
                    leaf(1, 0.12, 0.86, 0.022)
                }
                "gras" -> stamped(empty(tone = -0.3), empty(), empty(tone = 0.28)) { p, d, dice ->
                    for (k in 0 until 4) {
                        val (x, y) = d.x + d.r * (dice.next() - 0.5) * 0.7 to d.y + d.r * (0.62 + 0.25 * dice.next())
                        val high = d.r * (0.7 + 1.1 * dice.next().pow(1.5))
                        val (a, bend) = (dice.next() - 0.5) * 0.5 + d.turn to (dice.next() - 0.5) * 0.9
                        val wide = d.r * (0.03 + 0.03 * dice.next())
                        shape(p[k % 3], *Array(9) { j ->
                            val f = (if (j <= 4) j else 8 - j) / 4.0
                            val (u, v) = bend * high * f * f * 0.6 + (if (j <= 4) 1 else -1) * wide * (1 - f * f) to -high * f
                            Pt(x + u * cos(a) - v * sin(a), y + u * sin(a) + v * cos(a))
                        })
                    }
                }
                "kontur" -> listOf(coat(1.0, 1.0), one(lift = true) { p -> band(p, dots.map { Dot(it.x, it.y, it.angle, max(0.05, it.r - max(0.7, w * 0.09)), it.way) }) })
                // "Tusche", and what a newer app may bring.
                else -> listOf(one { band(it, dots.map { d -> Dot(d.x, d.y, d.angle, d.r * (0.33 + 0.67 * abs(sin(d.angle - 0.35))), d.way) }) })
            }, when (brush) {
                null, "buntstift" -> 0.3125
                "bleistift6b" -> 0.375
                "trockenpinsel" -> 0.625
                // Eight cells fill the tile, see Brushes.swift.
                "halbton" -> max(2L, Math.round(t.ink.width / 7)) / 32.0
                else -> 0.5
            }, if (brush in setOf("Lasur", "aquarellnass", "rauch")) t.ink.texture else 0.0, at,
                when (brush) { "halbton" -> "screen"; "kohleweich", "pastell", "schwamm" -> "rough"; else -> "fine" }, if (brush == "aquarellnass" || brush == "rauch") 1.25 else 0.625)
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
    private val lumps by lazy { field(listOf(256 to 0.45, 128 to 0.25, 40 to 0.3), 23uL) }
    private val cloud by lazy { field(listOf(8 to 0.4, 20 to 0.3, 64 to 0.2, 256 to 0.1), 11uL) }
    private val known = HashMap<String, android.graphics.Bitmap>()
    private fun tile(key: String, alpha: (Int) -> Double) = synchronized(known) {
        known.getOrPut(key) { android.graphics.Bitmap.createBitmap(IntArray(SIDE * SIDE) { ((alpha(it).coerceIn(0.0, 1.0) * 255).toInt() shl 24) }, SIDE, SIDE, android.graphics.Bitmap.Config.ARGB_8888).apply { setHasMipMap(true) } }
    }
    /** Paper that takes colour on the given share of its surface. */
    fun paper(share: Double, kind: String) = Math.round(share.coerceIn(0.0, 1.0) * 40).let { step ->
        val s = step / 40.0
        when (kind) {
            "rough" -> tile("r$step") { (s * 1.4 - 0.2 - lumps[it]) / 0.4 + 0.5 }
            // Round dots in diagonal rows that merge as the coverage grows.
            "screen" -> tile("s$step") { (it % SIDE to it / SIDE).let { (x, y) -> (s - 0.5 + (cos((x + y) / 16.0 * PI) + cos((x - y) / 16.0 * PI)) / 4) / 0.1 + 0.5 } }
            else -> tile("p$step") { (s * 1.16 - 0.08 - tooth[it]) / 0.16 + 0.5 }
        }
    }
    /** Pigment that dried unevenly. */
    fun pigment(strength: Double) = Math.round(strength.coerceIn(0.0, 1.0) * 20).let { step -> tile("w$step") { 1 - step / 20.0 * 0.62 * cloud[it] } }
}
