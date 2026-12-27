package de.inkadium.app

import android.util.Base64
import java.nio.charset.Charset
import kotlin.math.abs
import kotlin.math.roundToInt

/** Reads and writes the RTF that NSAttributedString makes on Mac and iPad. Same rules as rtf.js of the web app. */
object Rich {
    private val charsets = mapOf(0 to "windows-1252", 128 to "Shift_JIS", 129 to "EUC-KR", 134 to "GBK", 136 to "Big5", 161 to "windows-1253", 162 to "windows-1254", 177 to "windows-1255", 178 to "windows-1256", 186 to "windows-1257", 204 to "windows-1251", 238 to "windows-1250")
    private val families = listOf("Times New Roman", "Helvetica Neue", "Courier New", "Comic Sans MS", "Avenir Next", "Trebuchet MS", "American Typewriter", "Gill Sans", "Hoefler Text", "Noteworthy", "Bradley Hand").associateBy { it.replace(" ", "") }
    private val skipped = setOf("info", "stylesheet", "listtable", "listoverridetable", "generator", "header", "footer", "pntext", "pn")
    private val harmless = ("rtf ansi ansicpg deff deflang deflangfe cocoartf cocoatextscaling cocoaplatform cocoasubrtf uc pardirnatural pardirrtl pardirltr partightenfactor strikec ulc tx tqr tqc tqdec deftab widowctrl " +
        "nowidctlpar viewkind paperw paperh margl margr margt margb vieww viewh lang langfe langnp kerning ltrpar rtlpar ltrch rtlch itap ilvl viewscale fbidis ql hyphauto hyphfactor slmult").split(" ").toSet()
    private val zero = "expnd expndtw outl strokewidth strokec shad sa sb ri slleading slminimum slmaximum up dn embo impr caps scaps ls striked obliqueness glnam".split(" ").toSet()
    private val signs = mapOf("emdash" to "—", "endash" to "–", "bullet" to "•", "lquote" to "‘", "rquote" to "’", "ldblquote" to "“", "rdblquote" to "”", "tab" to "\t", "par" to "\n", "line" to "\u2028")

    private class Face(val name: String, val bold: Boolean, val italic: Boolean)
    private fun face(name: String): Face {
        val bold = Regex("Bold|Heavy|Black").containsMatchIn(name)
        val italic = Regex("Italic|Oblique").containsMatchIn(name)
        if (Regex("^\\.(AppleSystemUIFontMonospaced|SF(NS|UI)?Mono)").containsMatchIn(name)) return Face("Mono", bold, italic)
        if (name.startsWith(".")) return Face("System", bold, italic)
        val base = name.substringBefore('-')
        val style = name.substringAfter('-', "").replace(Regex("(PS)?MT$"), "")
        if (!Regex("(Regular|Roman|Bold|Italic|Oblique|BoldItalic|BoldOblique)?").matches(style)) return Face(name, false, false)
        val short = base.replace(Regex("(PS)?(MT)?$"), "")
        return Face(families[short] ?: if (Regex("[a-z][A-Z]").containsMatchIn(short)) name else short, style.startsWith("Bold"), Regex("Italic|Oblique").containsMatchIn(style))
    }

    private data class State(
        val font: Int = -1, val size: Double = 12.0, val bold: Boolean = false, val italic: Boolean = false, val underline: Boolean = false, val strike: Boolean = false, val sup: Int = 0, val cf: Int = 0, val cb: Int = 0,
        val align: String? = null, val li: Double = 0.0, val fi: Double = 0.0, val line: Double = 1.0, val sl: Int = 0, val to: String = "text", val link: String? = null, val uc: Int = 1, val field: StringBuilder? = null,
    )
    private val token = Regex("\\\\([a-zA-Z]+)(-?\\d+)? ?|\\\\'([0-9a-fA-F]{2})|\\\\([^a-zA-Z'])|([{}])|([^\\\\{}\\r\\n]+)|[\\r\\n]+")

    fun read(base64: String): List<Run> {
        val source = String(Base64.decode(base64, Base64.DEFAULT), Charsets.ISO_8859_1)
        if (!source.startsWith("{\\rtf")) return emptyList()
        val fonts = mutableMapOf<Int, Pair<StringBuilder, IntArray>>()
        val colors = mutableMapOf<Int, String?>()
        class Text(val state: State) { val text = StringBuilder() }
        val runs = mutableListOf<Text>()
        var lossy = false
        var extended: String? = null
        var numbers = mutableListOf<Int>()
        var at = 0
        var count = 0
        var entry = 0
        var rgb = IntArray(3)
        var started = false
        var skip = 0
        val bytes = java.io.ByteArrayOutputStream()
        var s = State()
        val stack = ArrayDeque<State>()
        fun hex(v: List<Double>) = v.joinToString("") { it.roundToInt().coerceIn(0, 255).toString(16).padStart(2, '0') }.up()
        fun put(text: String) {
            when (s.to) {
                "text" -> { if (runs.lastOrNull()?.state !== s) runs += Text(s); runs.last().text.append(text) }
                "font" -> fonts[entry]?.first?.append(text)
                "color" -> for (c in text) if (c == ';') { colors[count++] = if (started) hex(rgb.map { it.toDouble() }) else null; rgb = IntArray(3); started = false }
                "extended" -> for (c in text) if (c == ';') {
                    if (extended == "srgb" && numbers.size == 3) colors[at] = hex(numbers.map { it / 100000.0 * 255 })
                    if (extended == "gray" && numbers.size == 1) colors[at] = hex(List(3) { numbers[0] / 100000.0 * 255 })
                    if (extended == null && at < 2) colors[at] = null
                    at++
                    extended = null
                    numbers = mutableListOf()
                }
                "address" -> s.field?.append(text)
            }
        }
        fun flush() {
            if (bytes.size() == 0) return
            val name = charsets[fonts[s.font]?.second?.get(0) ?: 0] ?: "windows-1252"
            put(String(bytes.toByteArray(), runCatching { Charset.forName(name) }.getOrDefault(Charsets.ISO_8859_1)))
            bytes.reset()
        }
        for (m in token.findAll(source)) {
            val (word, digits, code, sign, brace, text) = m.destructured
            if (code.isNotEmpty()) { if (skip > 0) skip-- else bytes.write(code.toInt(16)); continue }
            flush()
            val n = digits.toIntOrNull()
            val on = n != 0
            when {
                text.isNotEmpty() -> {
                    val rest = text.drop(skip)
                    skip = maxOf(0, skip - text.length)
                    if (rest.isNotEmpty()) put(String(rest.toByteArray(Charsets.ISO_8859_1), Charset.forName("windows-1252")))
                }
                brace == "{" -> { skip = 0; stack.addLast(s); s = s.copy() }
                brace == "}" -> { skip = 0; s = stack.removeLastOrNull() ?: s }
                sign.isNotEmpty() -> when (sign) {
                    "*" -> s = s.copy(to = "unknown")
                    "\n", "\r" -> put("\n")
                    "~" -> put("\u00a0")
                    "_" -> put("\u2011")
                    "\\", "{", "}" -> if (skip > 0) skip-- else put(sign)
                }
                word.isEmpty() -> {}
                word == "fonttbl" -> s = s.copy(to = "font")
                word == "colortbl" -> s = s.copy(to = "color")
                word == "expandedcolortbl" -> { at = 0; s = s.copy(to = "extended") }
                word == "field" -> s = s.copy(field = StringBuilder())
                word == "fldinst" -> s = s.copy(to = "address", field = s.field ?: StringBuilder())
                word == "fldrslt" -> {
                    val link = Regex("^\\s*HYPERLINK\\s+\"([^\"]*)\"").find(s.field ?: "")?.groupValues?.get(1)
                    if (link == null) lossy = true
                    s = s.copy(to = "text", link = link)
                }
                word in skipped -> s = s.copy(to = "unknown")
                word == "pict" || word == "NeXTGraphic" || word == "object" -> { lossy = true; s = s.copy(to = "unknown") }
                s.to == "unknown" -> {}
                s.to == "font" -> if (word == "f") { entry = n ?: 0; fonts[entry] = StringBuilder() to intArrayOf(0) } else if (word == "fcharset") fonts[entry]?.second?.set(0, n ?: 0)
                s.to == "color" -> listOf("red", "green", "blue").indexOf(word).let { if (it >= 0) { rgb[it] = n ?: 0; started = true } }
                s.to == "extended" -> when { word == "cssrgb" -> extended = "srgb"; word == "csgray" -> extended = "gray"; word == "c" -> numbers += n ?: 0; word.startsWith("cs") -> extended = "other" }
                word == "u" -> { put(((n ?: 0) and 0xffff).toChar().toString()); skip = s.uc }
                word in signs -> put(signs.getValue(word))
                else -> {
                    s = when (word) {
                        "uc" -> s.copy(uc = n ?: 1)
                        "f" -> s.copy(font = n ?: 0)
                        "fs" -> s.copy(size = (n ?: 24) / 2.0)
                        "fsmilli" -> s.copy(size = (n ?: 12000) / 1000.0)
                        "b" -> s.copy(bold = on)
                        "i" -> s.copy(italic = on)
                        "ul" -> s.copy(underline = on)
                        "ulnone" -> s.copy(underline = false)
                        "strike" -> s.copy(strike = on)
                        "super" -> s.copy(sup = if (on) 1 else 0)
                        "sub" -> s.copy(sup = if (on) -1 else 0)
                        "nosupersub" -> s.copy(sup = 0)
                        "cf" -> s.copy(cf = n ?: 0)
                        "cb", "highlight" -> s.copy(cb = n ?: 0)
                        "plain" -> State(align = s.align, li = s.li, fi = s.fi, line = s.line, sl = s.sl, to = s.to, link = s.link, uc = s.uc, field = s.field)
                        "pard" -> s.copy(align = null, li = 0.0, fi = 0.0, line = 1.0, sl = 0)
                        "ql" -> s.copy(align = null)
                        "qc" -> s.copy(align = "center")
                        "qr" -> s.copy(align = "right")
                        "qj" -> s.copy(align = "justify")
                        "li" -> s.copy(li = (n ?: 0) / 20.0)
                        "fi" -> s.copy(fi = (n ?: 0) / 20.0)
                        "sl" -> s.copy(sl = n ?: 0)
                        "slmult" -> s.copy(line = if (s.sl > 0) s.sl / 240.0 else 1.0, sl = 0)
                        else -> { if (if (word in zero) (n ?: 1) != 0 else word !in harmless) lossy = true; s }
                    }
                    if (word == "tx" && (n ?: 0) % 560 != 0) lossy = true
                }
            }
        }
        flush()
        val out = mutableListOf<Run>()
        var para: State? = null
        for (r in runs) {
            val a = r.state
            val f = face((fonts[a.font]?.first?.toString() ?: "Helvetica").substringBefore(';').trim())
            if (a.sl != 0) lossy = true
            // The first characters of a paragraph decide about all of it.
            for (part in Regex("[^\\n]*\\n|[^\\n]+").findAll(r.text)) {
                val p = para ?: a.also { para = it }
                out += Run(part.value, f.name, a.size, colors[a.cf] ?: "000000", a.bold || f.bold, a.italic || f.italic, a.underline, a.strike, a.sup, colors[a.cb], a.link, p.align, p.li + p.fi, 0.0 - p.fi, p.line)
                if (part.value.endsWith("\n")) para = null
            }
        }
        // A paragraph keeps its own run unless the next one looks the same.
        return joined(if (lossy) out.map { it.copy(lossy = true) } else out)
    }

    /** Base64 of the RTF, or null if something could not be written without loss. */
    fun write(runs: List<Run>): String? {
        val fonts = mutableListOf<String>()
        val colors = mutableListOf<String>()
        fun <T> index(l: MutableList<T>, v: T): Int { if (v !in l) l += v; return l.indexOf(v) }
        val body = StringBuilder()
        var fresh = true
        for (r in runs) {
            val ok = !r.lossy && r.size > 0 && r.size < 2000 && listOfNotNull(r.color, r.back).all { Regex("[0-9a-fA-F]{6}").matches(it) } && (r.link == null || Regex("[\\x21-\\x7e&&[^\"\\\\{}]]+").matches(r.link)) &&
                Regex("[\\x20-\\x7e&&[^\\\\{};]]+").matches(r.face) && r.text.none { it < '\t' || it in '\u000b'..'\u001f' || it == '\ufffc' } && r.line > 0
            if (!ok) return null
            if (r.text.isEmpty()) continue
            val f = index(fonts, when (r.face) { "System" -> ".AppleSystemUIFont"; "Mono" -> ".AppleSystemUIFontMonospaced-Regular"; else -> r.face })
            val cf = index(colors, r.color.up()) + 2
            val cb = r.back?.let { index(colors, it.up()) + 2 } ?: 1
            val half = r.size * 2
            val letters = "\\f$f\\b${if (r.bold) 1 else 0}\\i${if (r.italic) 1 else 0}\\fs${half.roundToInt()}${if (half % 1.0 == 0.0) "" else "\\fsmilli${(r.size * 1000).roundToInt()}"} \\cf$cf \\cb$cb " +
                "${if (r.underline) "\\ul" else "\\ulnone"} ${if (r.strike) "\\strike \\strikec$cf" else "\\strike0\\striked0"} ${when (r.sup) { 1 -> "\\super"; -1 -> "\\sub"; else -> "\\nosupersub" }} "
            for (part in Regex("[^\\n]*\\n|[^\\n]+").findAll(r.text)) {
                if (fresh) {
                    val first = (r.indent * 20).roundToInt()
                    val rest = (r.hang * 20).roundToInt()
                    body.append("\\pard").append((1..12).joinToString("") { "\\tx${560 * it}" })
                    if (first + rest != 0) body.append("\\li${first + rest}")
                    if (rest != 0) body.append("\\fi${-rest}")
                    if (abs(r.line - 1) > 1e-9) body.append("\\sl${(r.line * 240).roundToInt()}\\slmult1")
                    body.append("\\pardirnatural").append(mapOf("center" to "\\qc", "right" to "\\qr", "justify" to "\\qj")[r.align] ?: "").append("\\partightenfactor0\n")
                }
                fresh = part.value.endsWith("\n")
                val words = letters + buildString {
                    for (c in part.value) when {
                        c in "\\{}" -> append('\\').append(c)
                        c == '\n' -> append("\\\n")
                        c.code > 127 -> append("\\uc0\\u${if (c.code > 32767) c.code - 65536 else c.code} ")
                        else -> append(c)
                    }
                }
                body.append(if (r.link != null) "{\\field{\\*\\fldinst{HYPERLINK \"${r.link}\"}}{\\fldrslt $words}}" else words)
            }
        }
        fun parts(c: String) = listOf(0, 2, 4).map { c.substring(it, it + 2).toInt(16) }
        val rtf = "{\\rtf1\\ansi\\ansicpg1252\\cocoartf2822\n\\cocoatextscaling0\\cocoaplatform0{\\fonttbl${fonts.withIndex().joinToString("") { (i, n) -> "\\f$i\\fnil\\fcharset0 $n;" }}}\n" +
            "{\\colortbl;\\red255\\green255\\blue255;${colors.joinToString("") { c -> parts(c).let { "\\red${it[0]}\\green${it[1]}\\blue${it[2]};" } }}}\n" +
            "{\\*\\expandedcolortbl;;${colors.joinToString("") { c -> "\\cssrgb" + parts(c).joinToString("") { "\\c${(it / 255.0 * 100000).roundToInt()}" } + ";" }}}\n$body}"
        return Base64.encodeToString(rtf.toByteArray(Charsets.ISO_8859_1), Base64.NO_WRAP)
    }
}
