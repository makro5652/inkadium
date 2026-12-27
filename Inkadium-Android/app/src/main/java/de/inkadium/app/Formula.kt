package de.inkadium.app

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Typeface
import kotlin.math.max
import kotlin.math.round

/** Sets the formulas of the app, by the same rules as Formula.swift. */
object Formula {
    /** "axis" is the common horizontal line of operators and fraction bars. */
    class Part(val width: Double, val height: Double, val axis: Double, val draw: (Canvas, Paint, Double, Double) -> Unit)
    private class At(val part: Part, val x: Double, val y: Double)

    private fun group(list: List<At>, w: Double, h: Double, axis: Double) = Part(w, h, axis) { c, p, x, y -> list.forEach { it.part.draw(c, p, x + it.x, y + it.y) } }
    private fun face(italic: Boolean) = if (italic) Typeface.create(Typeface.SERIF, Typeface.ITALIC) else Typeface.SERIF
    private fun glyph(text: String, size: Double, italic: Boolean = false): Part {
        val inset = size * if (italic) 0.065 else 0.03
        val w = Paint(Paint.SUBPIXEL_TEXT_FLAG).apply { typeface = face(italic); textSize = 100f }.measureText(text) * size / 100
        return Part(w + 2 * inset, size * 1.1499, size * (0.8911 - 0.26)) { c, p, x, y ->
            p.style = Paint.Style.FILL
            p.typeface = face(italic)
            p.textSize = size.toFloat()
            c.drawText(text, (x + inset).toFloat(), (y + round(size * 0.8911)).toFloat(), p)
        }
    }
    private fun row(parts: List<Part>): Part {
        val axis = parts.maxOfOrNull { it.axis } ?: 0.0
        var x = 0.0
        val list = parts.map { At(it, x, axis - it.axis).also { a -> x += a.part.width } }
        return group(list, x, axis + (parts.maxOfOrNull { it.height - it.axis } ?: 0.0), axis)
    }
    private fun line(c: Canvas, p: Paint, thick: Double, x: Double, y: Double, vararg points: Double) {
        val path = Path()
        for (i in points.indices step 2) (x + points[i]).toFloat().let { a -> (y + points[i + 1]).toFloat().let { b -> if (i == 0) path.moveTo(a, b) else path.lineTo(a, b) } }
        p.style = Paint.Style.STROKE
        p.strokeWidth = thick.toFloat()
        c.drawPath(path, p)
        p.style = Paint.Style.FILL
    }
    private fun over(a: Part, b: Part, em: Double): Part {
        val w = max(a.width, b.width) + em * 0.42
        val axis = a.height + em * 0.1
        val y = axis + em * 0.1
        val body = group(listOf(At(a, (w - a.width) / 2, 0.0), At(b, (w - b.width) / 2, y)), w, y + b.height, axis)
        return Part(w, body.height, axis) { c, p, x, top -> body.draw(c, p, x, top); line(c, p, em * 0.055, x, top, em * 0.06, axis, w - em * 0.06, axis) }
    }
    private fun radical(inner: Part, em: Double, index: Part? = null): Part {
        val x = max(0.0, (index?.width ?: 0.0) - em * 0.28)
        val w = x + em * 0.72 + inner.width + em * 0.1
        val h = inner.height + em * 0.19
        return Part(w, h, inner.axis + em * 0.19) { c, p, left, top ->
            inner.draw(c, p, left + x + em * 0.72, top + em * 0.19)
            index?.draw?.invoke(c, p, left, top)
            line(c, p, em * 0.055, left, top, x, h * 0.6, x + em * 0.15, h * 0.53, x + em * 0.32, h * 0.93, x + em * 0.62, em * 0.06, w, em * 0.06)
        }
    }
    private fun scripts(base: Part, upper: Part?, lower: Part?, limits: Boolean): Part {
        val w = max(upper?.width ?: 0.0, lower?.width ?: 0.0)
        val total = if (limits) max(w, base.width) else base.width + w
        val top = max(0.0, (upper?.height ?: 0.0) - if (limits) 0.0 else base.axis * 0.64)
        val bottom = top + if (limits) base.height else max(base.axis + base.height * 0.16, base.height * 0.64)
        val list = listOfNotNull(
            At(base, if (limits) (total - base.width) / 2 else 0.0, top),
            upper?.let { At(it, if (limits) (total - it.width) / 2 else base.width, 0.0) },
            lower?.let { At(it, if (limits) (total - it.width) / 2 else base.width, bottom) },
        )
        return group(list, total, max(top + base.height, bottom + (lower?.height ?: 0.0)), top + base.axis)
    }
    private fun matrix(rows: List<List<Part>>, em: Double): Part {
        val widths = List(rows.maxOf { it.size }) { i -> rows.maxOf { it.getOrNull(i)?.width ?: 0.0 } }
        val list = mutableListOf<At>()
        var y = 0.0
        for (cells in rows) {
            val r = row(cells)
            var x = 0.0
            cells.forEachIndexed { i, b -> list += At(b, x + (widths[i] - b.width) / 2, y + r.axis - b.axis); x += widths[i] + em * 0.6 }
            y += r.height + em * 0.2
        }
        val h = y - em * 0.2
        return group(list, widths.sum() + (widths.size - 1) * em * 0.6, h, h / 2)
    }

    private val symbols = mapOf(
        "times" to "×", "cdot" to "·", "div" to "÷", "plusminus" to "±", "minusplus" to "∓", "+-" to "±", "-+" to "∓", "<=" to "≤", ">=" to "≥", "<>" to "≠", "!=" to "≠", "approx" to "≈",
        "neq" to "≠", "le" to "≤", "ge" to "≥", "equiv" to "≡", "infinity" to "∞", "infty" to "∞", "in" to "∈", "notin" to "∉", "subset" to "⊂", "union" to "∪", "intersection" to "∩",
        "rightarrow" to "→", "leftarrow" to "←", "leftrightarrow" to "↔", "->" to "→", "=>" to "⇒", "partial" to "∂", "nabla" to "∇", "setR" to "ℝ", "setN" to "ℕ", "setZ" to "ℤ",
        "setQ" to "ℚ", "setC" to "ℂ", "sum" to "∑", "prod" to "∏", "int" to "∫", "-" to "−", "*" to "·", "pi" to "π",
    ) + "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon phi chi psi omega".split(" ")
        .mapIndexed { i, n -> "%$n" to "αβγδεζηθικλμνξοπρστυφχψω"[i].toString() }
    private val padded = "= + − × · ÷ ± ∓ ≤ ≥ < > ≠ ≈ → ↔ ⇒ ∈".split(" ").toSet()
    private val ends = setOf("", "}", ")", "]", "#", "##")
    private val token = Regex("\"[^\"]*\"|%?[A-Za-z]+|[0-9]+(?:[.,][0-9]+)?|##|<=|>=|<>|!=|\\+-|-\\+|->|=>|\\S")

    /** Throws a German sentence if the term is not complete. */
    fun set(source: String, size: Double): Part {
        require(source.isNotBlank()) { "Term eingeben" }
        require(source.length <= 4096) { "Der Term ist zu lang." }
        val tokens = token.findAll(source).map { it.value }.filter { it != "left" && it != "right" }.toList()
        require(tokens.size <= 512) { "Bitte den Term aufteilen." }
        val parser = Parser(tokens)
        val value = parser.sequence(size, 0)
        require(parser.now.isEmpty()) { "Unerwartetes Zeichen „${parser.now}“" }
        return value
    }
    private class Parser(val tokens: List<String>) {
        var pos = 0
        val now get() = tokens.getOrElse(pos) { "" }
        fun take() = now.also { pos++ }
        fun sequence(em: Double, depth: Int): Part {
            val rows = mutableListOf<List<Part>>()
            var parts = mutableListOf<Part>()
            while (now !in ends) {
                if (now == "newline") {
                    require(parts.isNotEmpty()) { "Leere Formelzeile" }
                    take()
                    rows += listOf(row(parts))
                    parts = mutableListOf()
                    continue
                }
                var base = term(em, depth)
                if (now == "over") { take(); base = over(base, term(em, depth), em) }
                parts += base
            }
            require(parts.isNotEmpty()) { "Ein Ausdruck fehlt." }
            return if (rows.isEmpty()) row(parts) else matrix(rows + listOf(listOf(row(parts))), em)
        }
        fun term(em: Double, depth: Int): Part {
            val limits = now in setOf("sum", "prod", "int", "lim")
            val base = atom(em, depth)
            var upper: Part? = null
            var lower: Part? = null
            while (now in setOf("^", "_", "sup", "sub", "from", "to")) {
                val up = take() in setOf("^", "sup", "to")
                require((if (up) upper else lower) == null) { "Doppelter Index. Bitte mit { } gruppieren." }
                val arg = atom(max(6.0, em * 0.68), depth + 1)
                if (up) upper = arg else lower = arg
            }
            return if (upper != null || lower != null) scripts(base, upper, lower, limits) else base
        }
        fun atom(em: Double, depth: Int): Part {
            require(depth < 36) { "Zu viele verschachtelte Gruppen." }
            require(now !in ends && now !in setOf("^", "_", "over", "from", "to", "sup", "sub", "newline")) { "Ein Ausdruck fehlt." }
            val word = take()
            mapOf("{" to "}", "(" to ")", "[" to "]")[word]?.let { close ->
                val content = sequence(em, depth + 1)
                require(now == close) { "„$close“ fehlt." }
                take()
                if (word == "{") return content
                val scale = max(em, content.height * 0.95)
                return row(listOf(glyph(word, scale), content, glyph(close, scale)))
            }
            when (word) {
                "frac" -> return over(atom(em, depth + 1), atom(em, depth + 1), em)
                "sqrt" -> return radical(atom(em, depth + 1), em)
                "nroot" -> { val index = atom(max(6.0, em * 0.55), depth + 1); return radical(atom(em, depth + 1), em, index) }
                "matrix", "stack" -> {
                    require(take() == "{") { "Nach $word fehlt { … }." }
                    val rows = mutableListOf<List<Part>>()
                    var cells = mutableListOf<Part>()
                    while (true) {
                        cells += sequence(em, depth + 1)
                        if (now == "#" && word == "matrix") { take(); continue }
                        require(rows.isEmpty() || rows[0].size == cells.size) { "Die Matrixzeilen brauchen gleich viele Spalten." }
                        rows += cells
                        cells = mutableListOf()
                        val sign = take()
                        if (sign == "}") return matrix(rows, em)
                        require(sign == "##" || sign == "#" && word == "stack") { "„}“ fehlt." }
                    }
                }
            }
            if (word.startsWith("\"")) { require(word.length > 1) { "Anführungszeichen schließen." }; return glyph(word.substring(1, word.length - 1), em) }
            if (word.startsWith("%")) symbols[word.low()]?.let { return glyph(if (word == word.up()) it.up() else it, em) }
            val mapped = symbols[word] ?: word
            return glyph(if (mapped in padded) "\u2009$mapped\u2009" else mapped, if (word in setOf("sum", "prod", "int")) em * 1.5 else em, word.length == 1 && word[0].isLetter())
        }
    }
}
