package de.inkadium.app

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.util.LruCache
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.round

/** Text with one look. See Rich.kt for where it comes from. */
data class Run(
    val text: String, val face: String = "System", val size: Double = 12.0, val color: String = "000000",
    val bold: Boolean = false, val italic: Boolean = false, val underline: Boolean = false, val strike: Boolean = false,
    val sup: Int = 0, val back: String? = null, val link: String? = null,
    val align: String? = null, val indent: Double = 0.0, val hang: Double = 0.0, val line: Double = 1.0, val lossy: Boolean = false,
) {
    fun alike(o: Run) = copy(text = "") == o.copy(text = "")
}

fun joined(runs: List<Run>): List<Run> {
    val out = mutableListOf<Run>()
    for (r in runs) {
        if (r.text.isEmpty()) continue
        val last = out.lastOrNull()
        if (last != null && last.alike(r)) out[out.size - 1] = last.copy(text = last.text + r.text) else out += r
    }
    return out
}

/** Lays out and draws text with the line heights, wrapping, indents and tabs of the Mac app. */
object Texts {
    class Part(val run: Run, var text: String, var x: Double, var w: Double, val y: Double, val top: Double, val height: Double, val tab: Boolean)
    class Layout(val width: Double, val height: Double, val parts: List<Part>)

    // Ascent, descent and leading for size 1, as macOS reports them. Lines then fit the boxes of the app.
    private val metrics = mapOf(
        "System" to doubleArrayOf(0.9668, 0.2109, 0.0), "Mono" to doubleArrayOf(0.9668, 0.2109, 0.0), "Times New Roman" to doubleArrayOf(0.8911, 0.2163, 0.0425),
        "Helvetica Neue" to doubleArrayOf(0.952, 0.213, 0.028), "Arial" to doubleArrayOf(0.9053, 0.2119, 0.0327), "Georgia" to doubleArrayOf(0.917, 0.2192, 0.0),
        "Courier New" to doubleArrayOf(0.8325, 0.3003, 0.0), "Menlo" to doubleArrayOf(0.9282, 0.2358, 0.0), "Avenir Next" to doubleArrayOf(1.0, 0.366, 0.0),
        "Comic Sans MS" to doubleArrayOf(1.1021, 0.2915, 0.0), "Helvetica" to doubleArrayOf(0.77, 0.23, 0.0), "Verdana" to doubleArrayOf(1.0054, 0.21, 0.0),
    )
    private val faces = LruCache<String, Typeface>(60)
    fun typeface(face: String, bold: Boolean, italic: Boolean): Typeface {
        val key = "$face/$bold/$italic"
        return faces.get(key) ?: Typeface.create(
            when {
                Regex("Courier|Menlo|Mono|Consolas|Andale").containsMatchIn(face) -> Typeface.MONOSPACE
                Regex("Times|Georgia|Palatino|Garamond|Baskerville|Didot|Serif|Cambria|Hoefler").containsMatchIn(face) -> Typeface.SERIF
                else -> Typeface.SANS_SERIF
            },
            if (bold && italic) Typeface.BOLD_ITALIC else if (bold) Typeface.BOLD else if (italic) Typeface.ITALIC else Typeface.NORMAL,
        ).also { faces.put(key, it) }
    }
    // Paint is not made for several threads. The sheet and the small pictures are drawn at the same time.
    private val paints = ThreadLocal.withInitial { Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply { hinting = Paint.HINTING_OFF } }
    private fun paint(r: Run) = paints.get()!!.apply {
        typeface = typeface(r.face, r.bold, r.italic)
        // Measured large, so that a line breaks at the same word at every zoom.
        textSize = 100f
    }
    fun width(r: Run, text: String) = paint(r).measureText(text) * r.size / 100
    private val word = Regex("\u2028|\t|[ \u3000]|[^\\s\u3000\\-–—/]*[-–—/]+|[^\\s\u3000\\-–—/]+|\\s")

    fun layout(runs: List<Run>, limit: Double = Double.POSITIVE_INFINITY, leading: Boolean = true): Layout {
        class Bit(val run: Run, val text: String, var x: Double, val w: Double, val space: Boolean, val tab: Boolean = false)
        class Para { val list = mutableListOf<Pair<Run, String>>(); var end: Run? = null; var empty: Run? = null }
        val parts = mutableListOf<Part>()
        var (width, height) = 0.0 to 0.0
        val edge = limit * 1.004 + 0.01
        val paras = mutableListOf(Para())
        for (run in runs) run.text.split("\n").forEachIndexed { i, text ->
            if (i > 0) { if (paras.last().end == null) paras.last().end = run; paras += Para() }
            if (text.isNotEmpty()) paras.last().list += run to text else if (paras.last().list.isEmpty()) paras.last().empty = run
        }
        for (p in paras) {
            val first = p.list.firstOrNull()?.first ?: p.end ?: p.empty ?: runs.lastOrNull() ?: continue
            val rest = first.indent + first.hang
            var line = mutableListOf<Bit>()
            var x = first.indent
            var start = x
            fun finish(last: Boolean) {
                while (!last && line.lastOrNull()?.space == true) line.removeAt(line.size - 1)
                var (up, down, lead) = Triple(0.0, 0.0, 0.0)
                for (r in line.map { it.run }.ifEmpty { listOf(first) }) {
                    val m = metrics[r.face] ?: metrics.getValue("System")
                    up = max(up, round(m[0] * r.size + if (r.sup == 1) ceil(0.45 * r.size) else 0.0))
                    down = max(down, round(m[1] * r.size + if (r.sup == -1) round(0.45 * r.size) else 0.0))
                    if (leading) lead = max(lead, m[2] * r.size)
                }
                val end = line.lastOrNull { !it.space }
                val used = end?.let { it.x + it.w } ?: start
                val free = if (limit.isFinite()) max(0.0, limit - used) else 0.0
                val spread = if (first.align == "justify" && !last) free / max(1, line.count { it.space }) else 0.0
                var shift = when (first.align) { "center" -> free / 2; "right" -> free; else -> 0.0 }
                val top = height
                val base = top + first.line * (up + down) - down
                var before: Part? = null
                for (b in line) {
                    b.x += shift
                    if (b.space) shift += spread
                    val o = before
                    // Neighbours are drawn together, which keeps the spacing between their letters.
                    if (o != null && o.run === b.run && spread == 0.0 && !b.tab && !o.tab) {
                        o.text += b.text
                        o.w = b.x + b.w - o.x
                    } else before = Part(
                        b.run, b.text, b.x, b.w + if (b.space) spread else 0.0,
                        base - when (b.run.sup) { 1 -> ceil(0.45 * b.run.size); -1 -> -round(0.45 * b.run.size); else -> 0.0 },
                        top, first.line * (up + down) + lead, b.tab,
                    ).also { parts += it }
                }
                width = max(width, used)
                height = top + first.line * (up + down) + lead
                line = mutableListOf()
                x = rest
                start = rest
            }
            // Words may consist of parts with different looks, so breaks are searched in the whole paragraph.
            var piece = 0
            var used = 0
            for (m in word.findAll(p.list.joinToString("") { it.second })) {
                val w = m.value
                val bits = mutableListOf<Pair<Run, String>>()
                var left = w.length
                while (left > 0) {
                    val (run, text) = p.list[piece]
                    val n = min(left, text.length - used)
                    bits += run to text.substring(used, used + n)
                    left -= n
                    used += n
                    if (used == text.length) { piece++; used = 0 }
                }
                if (w == "\u2028") { finish(true); continue }
                if (w == "\t") {
                    val next = (floor(x / 28 + 0.001) + 1) * 28
                    line += Bit(bits[0].first, "", x, next - x, true, true)
                    x = next
                    continue
                }
                val space = w.length == 1 && w[0].isWhitespace() && w != "\u00a0"
                val sizes = bits.map { (r, t) -> width(r, t) }
                if (!space && x + sizes.sum() > edge && line.isNotEmpty()) finish(false)
                if (!space && x + sizes.sum() > edge) {
                    // Longer than a line: broken between letters.
                    for ((r, t) in bits) {
                        var i = 0
                        while (i < t.length) {
                            val n = Character.charCount(t.codePointAt(i))
                            val c = t.substring(i, i + n)
                            val cw = width(r, c)
                            if (x + cw > limit && line.isNotEmpty()) finish(false)
                            line += Bit(r, c, x, cw, false)
                            x += cw
                            i += n
                        }
                    }
                    continue
                }
                bits.forEachIndexed { i, (r, t) -> line += Bit(r, t, x, sizes[i], space); x += sizes[i] }
            }
            finish(true)
        }
        return Layout(width, height, parts)
    }

    fun draw(c: Canvas, l: Layout, x: Double, y: Double) {
        for (p in l.parts) p.run.back?.let { c.drawRect((x + p.x).toFloat(), (y + p.top).toFloat(), (x + p.x + p.w).toFloat(), (y + p.top + p.height).toFloat(), paint(p.run).apply { color = rgb(it) }) }
        for (p in l.parts) {
            val q = paint(p.run)
            q.color = if (p.run.link != null) 0xFF0068DA.toInt() else rgb(p.run.color)
            q.textSize = p.run.size.toFloat()
            if (p.text.isNotEmpty()) c.drawText(p.text, (x + p.x).toFloat(), (y + p.y).toFloat(), q)
            val thick = max(0.5, p.run.size * 0.08)
            fun bar(at: Double) = c.drawRect((x + p.x).toFloat(), (y + p.y + at).toFloat(), (x + p.x + p.w).toFloat(), (y + p.y + at + thick).toFloat(), q)
            if (p.run.underline) bar(p.run.size * 0.03)
            if (p.run.strike) bar(-p.run.size * 0.29)
        }
    }

    // MARK: Text objects

    fun runs(t: Item): List<Run> {
        t.j.text("rich")?.let { rich -> runCatching { Rich.read(rich) }.getOrNull()?.takeIf { it.isNotEmpty() }?.let { return it } }
        return listOf(plain(t))
    }
    fun plain(t: Item) = Run(t.value, t.j.text("face") ?: "System", t.ink.width, t.ink.color, t.j.optBoolean("bold"), t.j.optBoolean("italic"), t.j.optBoolean("underline"))

    class Look(val text: Layout?, val formula: Formula.Part?)
    fun look(t: Item): Look = (t.look as? Look) ?: run {
        val f = if (t.j.optBoolean("formula")) runCatching { Formula.set(t.value, t.ink.width) }.getOrNull() else null
        Look(if (f == null) layout(runs(t), t.textWidth ?: Double.POSITIVE_INFINITY, t.textWidth != null) else null, f).also { t.look = it }
    }
    /** The box the app gives a text for its content. The place where the text starts stays. */
    fun fitted(t: Item): Item {
        val l = look(t)
        val text = l.text
        val (w, h) = when {
            text == null -> l.formula!!.let { it.width to it.height }
            t.role == "title" -> (t.textWidth ?: 400.0) to max(t.ink.width * 1.4, ceil(text.height) + 6)
            t.textWidth == null -> ceil(text.width) + 8 to ceil(text.height) + 8
            text.parts.firstOrNull()?.run?.align != null || '\n' in t.value -> t.textWidth to ceil(text.height) + 6
            else -> min(t.textWidth, ceil(text.width) + 6) to ceil(text.height) + 6
        }
        if (t.role != null) return t.boxed(Box(t.box.x, t.box.y, w, h))
        val at = t.turn(Pt(t.box.x, t.box.y))
        val (x, y) = w / 2 * t.sx to h / 2 * t.sy
        val (co, si) = kotlin.math.cos(t.angle) to kotlin.math.sin(t.angle)
        return t.boxed(Box(at.x + x * co - y * si - w / 2, at.y + x * si + y * co - h / 2, w, h))
    }
    /** The object with new text, or null if its look cannot be written without loss. */
    fun written(t: Item, list: List<Run>): Item? {
        val runs = joined(list)
        val one = runs.firstOrNull() ?: plain(t).copy(text = "")
        val simple = runs.all { it.alike(one) } && one.copy(text = "", face = "System", size = 12.0, color = "000000", bold = false, italic = false, underline = false) == Run("")
        val rich = if (simple) null else Rich.write(runs) ?: return null
        return fitted(t.edit {
            for (k in listOf("rich", "bold", "italic", "underline", "face")) remove(k)
            put("value", runs.joinToString("") { it.text })
            put("ink", t.ink.j.with { put("color", one.color).put("width", one.size) })
            if (one.bold) put("bold", true)
            if (one.italic) put("italic", true)
            if (one.underline) put("underline", true)
            if (one.face != "System") put("face", one.face)
            if (rich != null) put("rich", rich)
        })
    }
}

fun rgb(hex: String?): Int = 0xFF000000.toInt() or (hex?.takeIf { it.length == 6 }?.toIntOrNull(16) ?: 0)
