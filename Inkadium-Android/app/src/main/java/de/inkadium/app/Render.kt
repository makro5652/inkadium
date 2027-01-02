package de.inkadium.app

import android.graphics.Bitmap
import android.graphics.BlendMode
import android.graphics.Canvas
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RectF
import android.graphics.Shader
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/** What an object shows. */
sealed interface Picture {
    class Ready(val bitmap: Bitmap) : Picture
    data object Missing : Picture
    data object Later : Picture
}

fun Box.f() = RectF(x.toFloat(), y.toFloat(), r.toFloat(), b.toFloat())
fun Turn.matrix() = Matrix().also { it.setValues(floatArrayOf(a.toFloat(), c.toFloat(), e.toFloat(), b.toFloat(), d.toFloat(), f.toFloat(), 0f, 0f, 1f)) }

/** Rows and columns, also of tables from times when they were lines with "|". */
class Grid(t: Item) {
    val j: JSONObject = t.j.obj("cells") ?: run {
        val rows = if (t.value.isEmpty()) List(3) { listOf("", "", "") } else t.value.split("\n").map { l -> l.split("|").map { it.trim() } }
        val n = max(1, rows.maxOf { it.size })
        JSONObject().put("widths", array(List(n) { if (t.box.w > 0) max(40.0, t.box.w / n) else 138.0 })).put("data", array(rows.mapIndexed { i, row ->
            array(List(n) { k ->
                JSONObject().put("value", row.getOrElse(k) { "" }).put("style", JSONObject().put("face", "System").put("size", 14).put("fg", t.ink.color).put("bg", if (i > 0) "FFFFFF" else "D8EFEC").put("bold", i == 0).put("italic", false).put("underline", false).put("align", 0))
            })
        }))
    }
    class Cell(val value: String, val back: String, val size: Double, val text: Texts.Layout)
    val widths = j.optJSONArray("widths").let { a -> List(a?.length() ?: 0) { a!!.optDouble(it, 138.0) } }
    val cells: List<List<Cell>> = j.optJSONArray("data").let { d ->
        List(d?.length() ?: 0) { i ->
            val row = d!!.optJSONArray(i) ?: JSONArray()
            widths.mapIndexed { k, w ->
                val c = row.optJSONObject(k) ?: JSONObject()
                val s = c.obj("style") ?: JSONObject()
                val size = s.optDouble("size", 14.0)
                val run = Run(c.text("value") ?: "", s.text("face") ?: "System", size, s.text("fg") ?: "000000", s.optBoolean("bold"), s.optBoolean("italic"), s.optBoolean("underline"), align = when (s.optInt("align")) { 1 -> "center"; 2 -> "right"; else -> null })
                Cell(run.text, s.text("bg") ?: "FFFFFF", size, Texts.layout(listOf(run), w - 14))
            }
        }
    }
    val heights = cells.map { row -> max(34.0, (row.maxOfOrNull { max(ceil(it.text.height), ceil(it.size * 1.25)) } ?: 0.0) + 14) }
    val width = widths.sum()
    val height = heights.sum()

    /** One cell of "t" anew. Null if rows, columns or this cell are no longer as in "from". */
    fun written(t: Item, from: Item, row: Int, col: Int, text: String): Item? {
        val was = of(from)
        if (was.cells.size != cells.size || was.widths.size != widths.size) return null
        val old = was.cells.getOrNull(row)?.getOrNull(col) ?: return null
        if (cells[row][col].value != old.value) return null
        val data = j.optJSONArray("data") ?: return null
        val line = data.optJSONArray(row) ?: return null
        val cell = line.optJSONObject(col) ?: return null
        val cells = array(List(line.length()) { if (it == col) cell.with { put("value", text) } else line.get(it) })
        return with(t, j.with { put("data", array(List(data.length()) { if (it == row) cells else data.get(it) })) })
    }

    /** Row and column at a place of the sheet. */
    fun at(t: Item, p: Pt): Pair<Int, Int>? {
        if (widths.isEmpty() || cells.isEmpty()) return null
        val q = t.turn.back()(p)
        var x = (q.x - t.box.x) * width / t.box.w
        var y = (q.y - t.box.y) * height / t.box.h
        var (row, col) = 0 to 0
        while (col < widths.size - 1 && x > widths[col]) x -= widths[col++]
        while (row < heights.size - 1 && y > heights[row]) y -= heights[row++]
        return row to col
    }

    companion object {
        fun of(t: Item) = (t.look as? Grid) ?: Grid(t).also { t.look = it }
        /** The table with other cells, in the box they need. */
        fun with(t: Item, cells: JSONObject): Item {
            val next = t.edit { put("cells", cells) }
            val g = of(next)
            return next.edit { put("value", g.cells.joinToString("\n") { r -> r.joinToString(" | ") { it.value } }) }.boxed(Box(t.box.x, t.box.y, g.width, g.height))
        }
    }
}

/** Draws the objects of a page. One instance for each thread. */
class Painter(private val pictures: (String, Int) -> Picture) {
    private val p = Paint(Paint.ANTI_ALIAS_FLAG)
    private class Outline(val path: Path)

    private inline fun Canvas.keep(draw: () -> Unit) { val n = save(); try { draw() } finally { restoreToCount(n) } }
    private fun pen(style: Paint.Style, color: Int, width: Double = 0.0) = p.apply {
        reset()
        isAntiAlias = true
        this.style = style
        this.color = color
        strokeWidth = width.toFloat()
    }
    private fun shade(t: Item, tone: Double = 0.0) = if (!t.ink.gradient) null else LinearGradient(0f, 0f, max(0.01, t.box.w).toFloat(), max(0.01, t.box.h).toFloat(), toned(rgb(t.ink.color), tone), toned(rgb(t.ink.end), tone), Shader.TileMode.CLAMP)
    /** Towards white (positive) or black (negative). */
    private fun toned(c: Int, tone: Double): Int {
        if (tone == 0.0) return c
        fun f(shift: Int) = (c shr shift and 255).let { (if (tone < 0) it * (1 + tone) else it + (255 - it) * tone).roundToInt() shl shift }
        return 0xFF000000.toInt() or f(16) or f(8) or f(0)
    }
    private fun label(c: Canvas, text: String, x: Double, y: Double, size: Double, color: String, bold: Boolean = false) = Texts.draw(c, Texts.layout(listOf(Run(text, size = size, color = color, bold = bold))), x, y)

    fun paper(c: Canvas, page: Page, area: Box, zoom: Double) {
        c.drawRect(area.f(), pen(Paint.Style.FILL, page.tint?.let(::rgb) ?: 0xFFFFFFFF.toInt()))
        var step = 5 * 72 / 25.4
        while (step * zoom < 6) step *= 5
        val left = floor(area.x / step) * step
        val top = floor(area.y / step) * step
        fun rows(y: Double) = generateSequence(y) { it + step }.takeWhile { it <= area.b }
        when (page.grid) {
            "Punkte" -> {
                pen(Paint.Style.STROKE, 0xFFBBCBDD.toInt(), 1.3).strokeCap = Paint.Cap.ROUND
                for (b in rows(top)) {
                    val line = FloatArray(2 * (((area.r - left) / step).toInt() + 1))
                    for (i in line.indices step 2) { line[i] = (left + i / 2 * step).toFloat(); line[i + 1] = b.toFloat() }
                    c.drawPoints(line, p)
                }
            }
            "Karos", "Linien" -> {
                pen(Paint.Style.STROKE, 0xFFD9E3ED.toInt(), 0.5)
                if (page.grid == "Karos") generateSequence(left) { it + step }.takeWhile { it <= area.r }.forEach { c.drawLine(it.toFloat(), area.y.toFloat(), it.toFloat(), area.b.toFloat(), p) }
                rows(top).forEach { c.drawLine(area.x.toFloat(), it.toFloat(), area.r.toFloat(), it.toFloat(), p) }
            }
        }
    }

    /** The visible part of a page. "plain" leaves out private objects, for printing and sharing. */
    fun page(c: Canvas, page: Page, area: Box, zoom: Double, skip: Set<String> = emptySet(), plain: Boolean = false, peeled: Set<String> = emptySet(), stop: () -> Boolean = { false }) {
        val s = page.size
        val seen = if (s == null) area else Box(max(0.0, area.x), max(0.0, area.y), min(s.x, area.r) - max(0.0, area.x), min(s.y, area.b) - max(0.0, area.y))
        if (seen.w <= 0 || seen.h <= 0) return
        c.keep {
            c.clipRect(seen.f())
            paper(c, page, seen, zoom)
            fun private(t: Item) {
                if (!t.hidden) return
                c.drawRect(t.bounds.f(), pen(Paint.Style.STROKE, 0xFFFF8D28.toInt(), 1 / zoom))
                label(c, "Privat", t.bounds.x, t.bounds.y - 16 / zoom, 12 / zoom, "FF8D28", true)
            }
            val list = page.items.filter { page.shows(it) && it.id !in skip && !(plain && (it.hidden || it.kind == "Druckrahmen")) && it.bounds.grown(24.0).touches(seen) }
            for (l in page.stack(list)) {
                if (stop()) return
                if (l.plain) for (t in l.list) { if (stop()) return; if (t.tape && t.id in peeled) uncovered(c, t) else item(c, t); private(t) }
                else {
                    layer(c, l)
                    // Frames and marks are no content and do not fade.
                    for (t in l.list + l.above.flatMap { it.list }) { if (t.kind == "Druckrahmen") item(c, t); private(t) }
                }
            }
        }
    }
    // Open tape keeps a dashed frame, dark below the colour, so that it can be found and closed again.
    private fun uncovered(c: Canvas, t: Item) = c.keep {
        if (t.turned) c.concat(t.turn.matrix())
        for ((color, width) in listOf(0x4D000000 to 1.6, rgb(t.fill ?: t.ink.color) to 0.9))
            c.drawRect(t.box.f(), pen(Paint.Style.STROKE, color, width).apply { pathEffect = DashPathEffect(floatArrayOf(6f, 4f), 0f) })
    }
    // Before Android 10, multiplying also multiplies what is transparent: a highlighter would vanish in a layer.
    private var apart = false
    /** A layer with a look of its own, drawn apart and then laid on the page. */
    private fun layer(c: Canvas, l: Page.Layer) {
        fun all(list: List<Item>) = list.forEach { if (it.kind != "Druckrahmen") item(c, it) }
        fun draw() {
            all(l.list)
            for (a in l.above) group(c, a) {
                all(a.list)
                c.saveLayer(null, paint(PorterDuff.Mode.DST_IN, 1.0))
                all(l.list)
                c.restore()
            }
        }
        if (l.fades) group(c, l, ::draw) else draw()
    }
    private fun paint(mode: PorterDuff.Mode?, alpha: Double) = Paint().apply { this.alpha = (255 * alpha).roundToInt(); mode?.let { xfermode = PorterDuffXfermode(it) } }
    private fun group(c: Canvas, l: Page.Layer, draw: () -> Unit) = c.keep {
        val modern = android.os.Build.VERSION.SDK_INT >= 29
        // White below leaves the page as it is where the layer is transparent.
        val white = !modern && l.blend == "Multiplizieren"
        val outer = apart
        c.saveLayer(null, if (white) paint(PorterDuff.Mode.MULTIPLY, 1.0) else paint(if (modern) null else old[l.blend], l.opacity).apply { if (modern) blendMode = blend(l.blend) })
        apart = true
        draw()
        apart = outer
        if (white) {
            c.drawPaint(paint(PorterDuff.Mode.DST_IN, l.opacity))
            c.drawColor(-1, PorterDuff.Mode.DST_OVER)
        }
    }
    // "Farbe" has no counterpart before Android 10 and is drawn as usual there.
    private val old = mapOf("Negativ multiplizieren" to PorterDuff.Mode.SCREEN, "Ineinanderkopieren" to PorterDuff.Mode.OVERLAY, "Abdunkeln" to PorterDuff.Mode.DARKEN, "Aufhellen" to PorterDuff.Mode.LIGHTEN)
    @androidx.annotation.RequiresApi(29)
    private fun blend(name: String) = when (name) {
        "Multiplizieren" -> BlendMode.MULTIPLY
        "Negativ multiplizieren" -> BlendMode.SCREEN
        "Ineinanderkopieren" -> BlendMode.OVERLAY
        "Abdunkeln" -> BlendMode.DARKEN
        "Aufhellen" -> BlendMode.LIGHTEN
        "Farbe" -> BlendMode.COLOR
        else -> BlendMode.SRC_OVER
    }

    fun item(c: Canvas, t: Item) {
        if (!t.sound) return
        c.keep {
            if (t.turned) c.concat(t.turn.matrix())
            // A damaged object must not take the page with it.
            runCatching { shape(c, t) }.onFailure { unknown(c, t, t.kind) }
        }
    }
    private fun shape(c: Canvas, t: Item) {
        when (t.kind) {
            "Bild", "PDF" -> {
                c.keep { picture(c, t) }
                val marks = t.j.obj("marks")?.optJSONArray(t.index.toString())?.objects().orEmpty()
                if (marks.isNotEmpty() && t.isMedia) {
                    c.clipRect(t.box.f())
                    c.translate(t.box.x.toFloat(), t.box.y.toFloat())
                    marks.forEach { item(c, Item(it)) }
                }
            }
            "Text" -> {
                val l = Texts.look(t)
                val f = l.formula
                if (f != null) return f.draw(c, pen(Paint.Style.FILL, rgb(t.ink.color)), t.box.x, t.box.y)
                if (t.role == "title") c.drawRect(t.box.x.toFloat(), (t.box.b + 2).toFloat(), t.box.r.toFloat(), (t.box.b + 3).toFloat(), pen(Paint.Style.FILL, 0xFFBFC6D0.toInt()))
                Texts.draw(c, l.text!!, t.box.x, t.box.y)
            }
            "Tabelle" -> table(c, t)
            "Audio", "Link", "Datei" -> if (t.asset != "kurslink") card(c, t)
            "Druckrahmen" -> c.drawRect(t.box.f(), pen(Paint.Style.STROKE, 0xFF00C3D0.toInt(), 1.0).apply { pathEffect = DashPathEffect(floatArrayOf(7f, 5f), 0f) })
            in lineKinds -> lines(c, t)
            else -> unknown(c, t, t.kind)
        }
    }
    private fun picture(c: Canvas, t: Item) {
        val b = when (val found = pictures(t.asset, t.index)) {
            is Picture.Ready -> found.bitmap
            Picture.Missing -> return label(c, (if (t.kind == "PDF") "PDF" else "Bild") + " fehlt", t.box.x, t.box.y, 16.0, "FF0000")
            Picture.Later -> return unknown(c, t, if (t.kind == "PDF") "PDF wird geladen …" else "Bild wird geladen …")
        }
        c.clipRect(t.box.f())
        val q = pen(Paint.Style.FILL, 0xFFFFFFFF.toInt()).apply { isFilterBitmap = true }
        if (t.kind == "PDF") {
            c.drawRect(t.box.f(), q)
            val z = min(t.box.w / b.width, t.box.h / b.height)
            val (w, h) = b.width * z to b.height * z
            return c.drawBitmap(b, null, Box(t.box.x + (t.box.w - w) / 2, t.box.y + (t.box.h - h) / 2, w, h).f(), q)
        }
        // The whole picture around the visible part.
        c.drawBitmap(b, null, t.whole.f(), q)
    }
    private fun unknown(c: Canvas, t: Item, text: String) {
        c.clipRect(t.box.f())
        c.drawRect(t.box.f(), pen(Paint.Style.FILL, 0xFFEEF1F4.toInt()))
        c.drawRect(t.box.grown(-0.5).f(), pen(Paint.Style.STROKE, 0xFFA3ABB6.toInt(), 1.0))
        label(c, text, t.box.x + 8, t.box.y + 6, 12.0, "5F6875")
    }
    private fun card(c: Canvas, t: Item) {
        c.clipRect(t.box.f())
        c.drawRoundRect(t.box.f(), 12f, 12f, pen(Paint.Style.FILL, 0xFFE3F4F1.toInt()))
        val linked = t.j.text("label")
        val (sign, title) = when (t.kind) { "Audio" -> "▶" to "AUDIO"; "Link" -> "↗" to if (linked == null) "WEBLINK" else "INKADIUM"; else -> "↧" to "ANHANG" }
        label(c, sign, t.box.x + 14, t.box.y + t.box.h / 2 - 13, 21.0, "006E63", true)
        label(c, title, t.box.x + 49, t.box.y + 9, 10.0, "006E63", true)
        label(c, linked ?: t.value, t.box.x + 49, t.box.y + 25, 13.0, "143444")
    }
    private fun table(c: Canvas, t: Item) {
        val g = Grid.of(t)
        c.translate(t.box.x.toFloat(), t.box.y.toFloat())
        c.scale((t.box.w / g.width).toFloat(), (t.box.h / g.height).toFloat())
        var y = 0.0
        g.cells.forEachIndexed { i, row ->
            var x = 0.0
            row.forEachIndexed { k, cell ->
                val r = Box(x, y, g.widths[k], g.heights[i])
                c.drawRect(r.f(), pen(Paint.Style.FILL, rgb(cell.back)))
                c.drawRect(r.f(), pen(Paint.Style.STROKE, 0xFF86ABAC.toInt(), 0.7))
                c.keep { c.clipRect(r.f()); Texts.draw(c, cell.text, x + 7, y + 6) }
                x += g.widths[k]
            }
            y += g.heights[i]
        }
    }
    private fun outline(t: Item): Path {
        (t.look as? Outline)?.let { return it.path }
        val path = Path()
        val (w, h) = t.box.w.toFloat() to t.box.h.toFloat()
        val pts = t.filtered
        if (t.kind == "Rechteck") path.addRect(0f, 0f, w, h, Path.Direction.CW)
        else if (t.kind == "Ellipse") path.addOval(0f, 0f, w, h, Path.Direction.CW)
        else if (pts.isNotEmpty()) {
            val (a, q) = pts.first() to pts.last()
            if (t.isStroke) Curve(pts).trace(path) else pts.forEachIndexed { i, s -> if (i == 0) path.moveTo(s.x.toFloat(), s.y.toFloat()) else path.lineTo(s.x.toFloat(), s.y.toFloat()) }
            if (pts.size == 1 || pts.size == 2 && dist(a, q) == 0.0) path.lineTo((a.x + 0.01).toFloat(), a.y.toFloat())
            if (t.kind == "Pfeil") {
                val o = kotlin.math.atan2(q.y - a.y, q.x - a.x)
                val l = max(12.0, t.ink.width * 4)
                for (d in listOf(-0.48, 0.48)) { path.moveTo(q.x.toFloat(), q.y.toFloat()); path.lineTo((q.x - l * cos(o + d)).toFloat(), (q.y - l * sin(o + d)).toFloat()) }
            }
        }
        t.look = Outline(path)
        return path
    }
    /** Keeps colour only where the paper takes it. The grain belongs to the place where the stroke began. */
    private fun grain(c: Canvas, r: RectF, tile: Bitmap, unit: Double, at: Pt) = c.drawRect(r, pen(Paint.Style.FILL, 0xFF000000.toInt()).apply {
        isFilterBitmap = true
        shader = android.graphics.BitmapShader(tile, Shader.TileMode.REPEAT, Shader.TileMode.REPEAT).apply { setLocalMatrix(Matrix().apply { setScale(unit.toFloat(), -unit.toFloat()); postTranslate(at.x.toFloat(), at.y.toFloat()) }) }
        xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN)
    })
    private fun lines(c: Canvas, t: Item) {
        c.translate(t.box.x.toFloat(), t.box.y.toFloat())
        if (t.isBrush) {
            val look = BrushLook.of(t)
            // Coats that take away colour or let paper through need a layer of their own.
            val whole = look.mottle > 0 || look.coats.any { it.lift }
            val room = RectF(0f, 0f, t.box.w.toFloat(), t.box.h.toFloat()).apply { inset(-t.ink.width.toFloat(), -t.ink.width.toFloat()) }
            if (whole) c.saveLayerAlpha(room, (255 * t.ink.opacity).toInt())
            for (coat in look.coats) {
                val alpha = (255 * coat.alpha * if (whole) 1.0 else t.ink.opacity).toInt()
                if (coat.paper != null) c.saveLayerAlpha(room, alpha)
                c.drawPath(coat.path, pen(Paint.Style.FILL, if (coat.white) 0xFFFFFFFF.toInt() else toned(rgb(t.ink.color), coat.tone)).apply {
                    if (!coat.white) shader = shade(t, coat.tone)
                    if (coat.paper == null) this.alpha = alpha
                    if (coat.lift) xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_OUT)
                })
                if (coat.paper != null) { grain(c, room, Grain.paper(coat.paper, look.paper), look.grain, look.anchor); c.restore() }
            }
            if (look.mottle > 0) grain(c, room, Grain.pigment(look.mottle), look.blotch, look.anchor)
            if (whole) c.restore()
            return
        }
        val path = outline(t)
        if (t.fill != null && t.closed) c.drawPath(path, pen(Paint.Style.FILL, rgb(t.fill)))
        c.drawPath(path, pen(Paint.Style.STROKE, rgb(t.ink.color), t.ink.width).apply {
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
            shader = shade(t)
            if (t.kind == "Textmarker") {
                alpha = 115
                if (android.os.Build.VERSION.SDK_INT >= 29) blendMode = BlendMode.MULTIPLY else if (!apart) xfermode = PorterDuffXfermode(PorterDuff.Mode.MULTIPLY)
            }
        })
    }
}
