package de.inkadium.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.util.Base64
import androidx.core.graphics.createBitmap
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream
import kotlin.math.ceil
import kotlin.math.min

/** A file of a course page is there but cannot be read. It may hold work that was never sent. */
class Unreadable(message: String) : java.io.IOException(message)

/** One course page on this device: what the server sent and the own objects above it. */
class Work(val base: JSONObject, val items: List<Item>, val answers: List<String>, val mark: String, val dirty: Boolean)

/** Courses are always read from the server. Work that was not sent yet waits in a file. */
class Courses(context: Context, private val api: Api) {
    private val dir = File(context.filesDir, "kurse")
    private val aside = File(context.filesDir, "kurse-beiseite")
    val staff get() = api.role != null && api.role != "student"
    val me get() = api.user ?: ""

    fun list() = api.call("courses").getJSONArray("courses").objects()
    fun course(id: String) = api.call("course") { put("course", id) }

    // MARK: Pages

    private fun file(id: String) = File(dir, "$me-$id.json.gz".also { require(Regex("[A-Za-z0-9.-]+").matches(it)) })
    /** Null only if there is no file. */
    fun kept(id: String): Work? {
        val f = file(id)
        if (!f.exists()) return null
        return try {
            val j = JSONObject(GZIPInputStream(f.inputStream()).use { String(it.readBytes()) })
            Work(j.getJSONObject("base"), j.getJSONArray("items").objects().map(::Item), j.getJSONArray("answers").strings(), j.getString("mark"), j.getBoolean("dirty"))
        } catch (e: Exception) { throw Unreadable("Die auf diesem Gerät gespeicherte Arbeit zu dieser Seite lässt sich nicht lesen.") }
    }
    @Synchronized fun keep(id: String, w: Work) {
        dir.mkdirs()
        val part = File(dir, "teil")
        GZIPOutputStream(part.outputStream()).use { it.write(JSONObject().put("base", w.base).put("items", array(w.items.map { t -> t.j })).put("answers", array(w.answers)).put("mark", w.mark).put("dirty", w.dirty).toString().toByteArray()) }
        if (!part.renameTo(file(id))) throw java.io.IOException("Der Speicher ist voll.")
    }
    fun forget(id: String) { file(id).delete() }
    private fun stored(): List<String> {
        val files = dir.listFiles() ?: if (dir.exists()) throw java.io.IOException("Der Speicher der Kursseiten lässt sich nicht lesen.") else emptyArray()
        return files.filter { it.name.startsWith("$me-") }.map { it.name.removePrefix("$me-").removeSuffix(".json.gz") }
    }
    fun unsent(): Boolean = stored().any { runCatching { kept(it) }.getOrNull()?.dirty == true }
    fun unreadable(): List<String> = stored().filter { runCatching { kept(it) }.isFailure }
    /** Moves a file out of the way of signing out and of new work. Nothing is deleted. */
    fun setAside(id: String) {
        aside.mkdirs()
        if (!file(id).renameTo(File(aside, "${file(id).name}.${System.currentTimeMillis()}"))) throw java.io.IOException("Die unlesbare Datei ließ sich nicht beiseitelegen.")
    }
    /** Stops signing out as long as work of this device would be lost. */
    fun mayLeave() {
        if (unsent()) throw java.io.IOException("Eine Kursseite ist noch nicht gesendet. Bitte öffne sie und sichere sie zuerst.")
        val n = unreadable().size
        if (n > 0) throw Unreadable((if (n == 1) "Die Arbeit zu einer Kursseite" else "Die Arbeit zu $n Kursseiten") + " auf diesem Gerät lässt sich nicht lesen. Vielleicht wurde sie noch nicht gesendet. Du kannst die Seite mit Verbindung öffnen oder dich trotzdem abmelden. Die unlesbare Datei wird dann beiseitegelegt und nicht gelöscht.")
    }
    /** Only what belongs to this account goes. Unsent work of an earlier one stays. */
    fun clear(account: String) {
        dir.listFiles()?.forEach { if (it.name.startsWith("$account-") || it.name == "teil") it.delete() }
        dir.delete() // Only if nothing is left.
    }

    /** What the server holds, and what of this device still differs from it. */
    class Opened(val work: Work, val other: Work?, val damaged: Boolean = false)
    fun open(id: String): Opened {
        var broken: Unreadable? = null
        val kept = try { kept(id) } catch (e: Unreadable) { broken = e; null }
        val now = try { api.call("page") { put("id", id) } } catch (e: java.io.IOException) {
            // Without a connection the last state of this device goes on.
            broken?.let { throw it }
            if (e is ServerError || kept == null) throw e
            return Opened(kept, null)
        }
        val fresh = fresh(now, mark(now))
        // New work must not overwrite what cannot be read.
        if (broken != null) setAside(id)
        if (kept == null) return Opened(fresh, null, broken != null)
        // Same version: the own strokes stay strokes, also after they were sent as a picture.
        if (kept.mark == fresh.mark) {
            val base = kept.base.with { put("page", now.getJSONObject("page")).put("feedback", now.opt("feedback")); if (!correcting(now)) put("correction", now.opt("correction") ?: JSONObject.NULL) }
            return Opened(Work(base, kept.items, kept.answers, kept.mark, kept.dirty), null)
        }
        if (!kept.dirty) forget(id)
        return Opened(fresh, kept.takeIf { it.dirty })
    }
    fun correcting(d: JSONObject) = staff && d.getJSONObject("page").text("area") == "student"
    fun editable(d: JSONObject) = d.getJSONObject("page").let { p -> if (staff) correcting(d) && p.text("state") == "submitted" else p.text("owner") == me && p.text("state") in setOf("open", "returned") }
    private fun red(d: JSONObject) = d.obj("correction")?.optJSONArray("content")?.objects().orEmpty()
    private fun mark(d: JSONObject) = "${d.getJSONObject("page").optInt("version")}" + if (correcting(d)) "/${d.obj("correction")?.optInt("rev") ?: 0}" else ""
    private fun fresh(d: JSONObject, mark: String): Work {
        val content = d.getJSONArray("content").objects()
        val own = if (correcting(d)) red(d) else if (editable(d)) content else emptyList()
        return Work(d, own.flatMapIndexed { i, c -> marks(c, sheets(d)[i]) }, content.map { it.text("answer") ?: "" }, mark, false)
    }
    /** The sheets lie below each other, like on the Mac. */
    fun sheets(d: JSONObject): List<Box> {
        var y = 0.0
        return d.getJSONArray("pages").objects().map { p -> papers.getValue(if (p.optBoolean("landscape")) "A4 Quer" else "A4 Hoch").let { s -> Box(0.0, y, s.x, s.y).also { y += s.y + 24 } } }
    }
    /** Strokes and texts that were made in the browser. */
    private fun marks(c: JSONObject, b: Box): List<Item> {
        fun ink(x: JSONObject, width: Double) = Ink.base().put("color", (x.text("color") ?: "#000000").drop(1)).put("width", width * b.w / 800).put("enabled", false)
        return c.optJSONArray("strokes")?.objects().orEmpty().mapNotNull { s ->
            val p = s.getJSONArray("points").let { a -> (0 until a.length()).map { a.getJSONArray(it) } }.map { Pt(b.x + it.getDouble(0) * b.w, b.y + it.getDouble(1) * b.h) }
            if (p.isEmpty()) null else Item.path("Stift", if (p.size == 1) listOf(p[0], Pt(p[0].x + 0.01, p[0].y)) else p, ink(s, s.optDouble("width", 3.0)))
        } + c.optJSONArray("texts")?.objects().orEmpty().map { t ->
            val x = b.x + t.optDouble("x") * b.w
            Texts.fitted(Item.make("Text", Box(x, b.y + t.optDouble("y") * b.h, maxOf(10.0, b.r - x), 30.0), ink(t, t.optDouble("size", 20.0))) { put("value", t.text("text") ?: "").put("textWidth", maxOf(10.0, b.r - x)) })
        }
    }
    /** The locked objects below the own ones. Their pictures go to "pin". */
    fun below(d: JSONObject, pin: (String, Bitmap) -> Unit): List<Item> {
        val (boxes, content, red) = Triple(sheets(d), d.getJSONArray("content").objects(), red(d))
        val own = editable(d)
        val id = d.getJSONObject("page").getString("id")
        fun fixed(t: Item) = t.edit { put("locked", true) }
        fun picture(src: String?, b: Box, name: String): Item? {
            if (src.isNullOrEmpty()) return null
            val data = Base64.decode(src.substringAfter(','), Base64.DEFAULT)
            val p = BitmapFactory.decodeByteArray(data, 0, data.size) ?: throw java.io.IOException("Ein Bild der Seite ist beschädigt.")
            pin(name, p)
            val k = min(b.w / p.width, b.h / p.height)
            return fixed(Item.make("Bild", around(b.middle, p.width * k, p.height * k)) { put("asset", name) })
        }
        return boxes.flatMapIndexed { i, b ->
            val c = content[i]
            val sent = c.text("snapshot")
            listOfNotNull(
                picture(if (sent.isNullOrEmpty()) d.getJSONArray("pages").getJSONObject(i).text("image") else sent, b, "$id-$i"),
                if (boxes.size > 1) fixed(Item.make("Druckrahmen", b)) else null,
            ) + (if (own && !staff) emptyList() else marks(c, b).map(::fixed)) +
                listOfNotNull(red.getOrNull(i)?.let { picture(it.text("snapshot"), b, "$id-$i-rot") }) + (if (own && staff) emptyList() else red.getOrNull(i)?.let { marks(it, b).map(::fixed) }.orEmpty())
        }
    }
    fun page(d: JSONObject, below: List<Item>, own: List<Item>): Page {
        val p = d.getJSONObject("page")
        val s = d.getJSONArray("pages").objects()
        return Page(JSONObject().put("v", 1).put("page", JSONObject().put("id", p.getString("id")).put("name", p.text("title") ?: "").put("grid", "Blanko").put("paper", if (s.size > 1) "Endlos" else if (s[0].optBoolean("landscape")) "A4 Quer" else "A4 Hoch"))).with(below + own)
    }

    // MARK: Sending

    private fun shot(b: Box, clear: Boolean, painter: Painter, page: Page): String {
        // Twice the size of the paper in points, like the Mac app.
        val p = createBitmap((b.w * 2).toInt(), (b.h * 2).toInt())
        val c = Canvas(p).apply { if (!clear) drawColor(-1); scale(2f, 2f); translate((-b.x).toFloat(), (-b.y).toFloat()) }
        if (clear) for (t in page.items) { if (!t.hidden && page.shows(t)) painter.item(c, t) } else painter.page(c, page, b, 2.0, plain = true)
        val out = ByteArrayOutputStream()
        p.compress(if (clear) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG, 86, out)
        p.recycle()
        return (if (clear) "data:image/png;base64," else "data:image/jpeg;base64,") + Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
    }
    /** Sends the own objects of a page. Returns the state of this device afterwards. */
    fun send(d: JSONObject, below: List<Item>, own: List<Item>, answers: List<String>, painter: Painter, submit: Boolean = false): Work {
        val p = d.getJSONObject("page")
        val id = p.getString("id")
        val boxes = sheets(d)
        val seen = own.filter { !it.hidden }
        if (correcting(d)) {
            // Pictures of an earlier correction stay in it.
            val before = below.filter { it.asset.endsWith("-rot") }
            val all = page(d, before, seen)
            val content = boxes.map { b -> JSONObject().put("snapshot", if (all.items.any { it.bounds.touches(b) }) shot(b, true, painter, all) else "") }
            val old = d.obj("correction")?.optInt("rev") ?: 0
            val rev = api.call("correct") { put("id", id).put("rev", old).put("base", p.optInt("version")).put("content", array(content)) }.getInt("rev")
            val base = d.with { put("correction", (obj("correction") ?: JSONObject().put("content", JSONArray())).with { put("rev", rev).put("base", p.optInt("version")).put("stale", false) }) }
            return Work(base, own, answers, mark(base), false).also { keep(id, it) }
        }
        val old = d.getJSONArray("content").objects()
        val all = page(d, below, seen)
        val content = boxes.mapIndexed { i, b ->
            // Untouched sheets keep the strokes of the browser as strokes.
            val first = marks(old[i], b)
            val mine = seen.filter { it.bounds.touches(b) }
            val same = first.size == mine.size && first.indices.all { same(first[it].j.with { remove("id") }, mine[it].j.with { remove("id") }) }
            (if (same) old[i] else JSONObject().put("snapshot", shot(b, false, painter, all))).with { put("answer", answers.getOrElse(i) { "" }) }
        }
        val r = api.call("save") { put("id", id).put("rev", p.getInt("rev")).put("submit", submit).put("content", array(content)) }
        val base = d.with { put("page", p.with { put("rev", r.getInt("rev")).put("version", r.getInt("version")).put("state", r.getString("state")) }) }
        return Work(base, own, answers, mark(base), false).also { keep(id, it) }
    }
    fun withdraw(d: JSONObject) { val p = d.getJSONObject("page"); api.call("withdraw") { put("id", p.getString("id")).put("rev", p.getInt("rev")) } }
    fun review(d: JSONObject, state: String, text: String) { val p = d.getJSONObject("page"); api.call("review") { put("id", p.getString("id")).put("rev", p.getInt("rev")).put("state", state).put("feedback", text) } }

    // MARK: Handing out

    /** A page of the own notebook as sheets of a course. Long pages are cut into several. */
    fun handOut(course: String, p: Page, painter: Painter): String {
        val a = p.area
        val wide = a.w > p.rect(0).h
        val s = papers.getValue(if (wide) "A4 Quer" else "A4 Hoch")
        val part = p.sheet?.y ?: (a.w * s.y / s.x)
        val n = ceil(a.h / part - 0.02).toInt().coerceAtLeast(1)
        if (n > 40) throw IllegalStateException("Höchstens 40 Blätter je Seite.")
        val title = p.name.trim().take(180).ifEmpty { "Seite" }
        val pages = (0 until n).map { i -> JSONObject().put("title", title).put("landscape", wide).put("image", shot(Box(a.x, a.y + i * part, a.w, part), false, painter, p)) }
        return api.call("createNode") { put("course", course).put("area", "prep").put("kind", "page").put("title", title).put("pages", array(pages)) }.getString("id")
    }
    fun distribute(id: String, all: Boolean, groups: List<String>, users: List<String>, due: Long?, check: Boolean) =
        api.call("distribute") { put("id", id).put("all", all).put("groups", array(groups)).put("users", array(users)).put("due", due ?: JSONObject.NULL).put("check", check) }
    fun newPage(course: String, title: String) = api.call("createNode") { put("course", course).put("area", "student").put("kind", "page").put("title", title) }.getString("id")
    fun seen(ids: List<String>) { api.call("seen") { put("ids", array(ids)) } }
}
