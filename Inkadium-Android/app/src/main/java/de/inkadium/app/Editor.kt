package de.inkadium.app

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONObject
import kotlin.math.max

enum class Tool(val label: String) { Hand("Ansehen"), Pen("Stift"), Eraser("Radierer"), Select("Auswahl"), Text("Text"), Shape("Formen") }

/** A pen with its look, named and set like those of the other apps. */
class Pen(val name: String, val kind: String, val factor: Double, val nib: String, val pressure: Boolean, val smooth: Int, color: String, width: Double, val sizes: List<Double>) {
    var color by mutableStateOf(color)
    var width by mutableStateOf(width)
    fun ink(): JSONObject = Ink.base().put("color", color).put("width", width * factor).put("smooth", smooth).put("nib", nib).put("pressure", pressure).put("presetTool", kind)
}
fun pens() = listOf(
    Pen("Füller", "Stift", 1.0, "fountain", true, 35, "000000", 2.5, listOf(1.4, 2.5, 5.0)),
    Pen("Kugelschreiber", "Stift", 1.0, "ball", false, 18, "000000", 1.4, listOf(1.4, 2.5, 5.0)),
    Pen("Bleistift", "Stift", 1.0, "pencil", true, 8, "515968", 1.7, listOf(1.0, 1.7, 3.5)),
    Pen("Pinsel", "Stift", 1.0, "brush", true, 52, "00877A", 5.2, listOf(3.0, 5.2, 9.0)),
    Pen("Filzstift", "Marker", 2.5, "felt", false, 22, "7743B6", 1.9, listOf(1.2, 1.9, 3.3)),
    Pen("Textmarker", "Textmarker", 5.0, "marker", false, 12, "FFCF12", 3.3, listOf(1.9, 3.3, 6.0)),
)
val shapeKinds = listOf("Linie", "Pfeil", "Rechteck", "Ellipse", "Dreieck", "Sechseck")

/** The open page with tools, selection and undo. Everything here belongs to the main thread. */
class Editor(val store: Store, val live: Live, val desk: Desk = Desk(), private val say: (String) -> Unit) {
    class Step(val before: Page, val after: Page)
    val pens get() = desk.pens
    var pen by desk::pen
    var tool by desk::tool
    var shape by desk::shape
    var wholeStrokes by desk::wholeStrokes
    var penOnly by desk::penOnly
    var selection by mutableStateOf(emptySet<String>())
    /** Counts every change, so that buttons and lists follow. */
    var tick by mutableIntStateOf(0)
        private set
    private val past = ArrayDeque<Step>()
    private val future = ArrayDeque<Step>()
    var changed: () -> Unit = {}

    val page: Page get() = live.page
    val canUndo get() = past.isNotEmpty()
    val canRedo get() = future.isNotEmpty()
    val chosen: List<Item> get() = page.items.filter { it.id in selection }

    fun refresh() {
        selection = selection.intersect(page.items.filter { !page.closed(it.layer) }.map { it.id }.toSet())
        tick++
        changed()
    }
    fun edit(change: (Page) -> Page): Boolean {
        page.readOnly?.let { say(it); return false }
        var step: Step? = null
        store.commit(live) { before -> change(before).also { step = Step(before, it) } }
        step?.takeIf { it.before !== it.after }?.let { past.addLast(it); if (past.size > 60) past.removeFirst(); future.clear() }
        refresh()
        return true
    }
    fun items(change: (List<Item>) -> List<Item>) = edit { it.with(change(it.items)) }
    /** Why nothing new can be put on the page. Everything made here belongs to the layer "Notizen". */
    val blocked get() = page.readOnly ?: if (page.closed("Notizen")) "Die Ebene „Notizen“ ist gesperrt." else null
    fun refuse() { blocked?.let(say) }
    /** "always" is for what would be lost otherwise, like a recording that has just ended. */
    fun add(list: List<Item>, choose: Boolean = false, always: Boolean = false): Boolean {
        if (!always) blocked?.let { say(it); return false }
        val ready = list.map { t -> t.edit { put("layer", "Notizen"); remove("role") } }
        val done = edit { p -> (if ("Notizen" in p.off) p.edit { put("off", array(p.off.filter { it != "Notizen" })) } else p).let { it.with(it.items + ready) } }
        if (done && choose) { tool = Tool.Select; selection = ready.map { it.id }.toSet(); refresh() }
        return done
    }
    fun change(list: List<Item>, f: (Item) -> Item) = list.map { it.id }.toSet().let { ids -> items { all -> all.map { if (it.id in ids) f(it) else it } } }

    /** Undoing is a new change. What came from other devices in the meantime stays. */
    fun undo(redo: Boolean = false) {
        page.readOnly?.let { say(it); return }
        val (from, to) = if (redo) future to past else past to future
        val s = from.removeLastOrNull() ?: return
        val (have, want) = if (redo) s.before to s.after else s.after to s.before
        // What the other way leads back to, as it was when the change went in.
        var old = page
        store.commit(live) { now ->
            old = now
            if (now === have) return@commit want
            val merged = Page(combine(have.json(), want.json(), now.json(), "page").body)
            val before = have.items.map { it.id }
            val current = now.items.map { it.id }
            val common = before.intersect(current.toSet())
            if (before.filter { it in common } != current.filter { it in common }) return@commit merged
            // Keep new objects in their slots.
            val byID = merged.items.associateBy { it.id }
            val ordered = want.items.mapNotNull { byID[it.id] }
            val ids = ordered.map { it.id }.toSet()
            val next = ordered.iterator()
            merged.with(merged.items.map { if (it.id in ids) next.next() else it })
        }
        to.addLast(if (redo) Step(old, page) else Step(page, old))
        selection = emptySet()
        refresh()
    }

    // MARK: Selection

    fun remove() { val ids = selection; items { l -> l.filter { it.id !in ids } } }
    fun copies(list: List<Item>, d: Double): List<Item> {
        val groups = HashMap<String, String>()
        return list.map { t -> t.moved(d, d).edit { put("id", newID()); t.group?.let { put("group", groups.getOrPut(it) { newID() }) } } }
    }
    fun duplicate() = add(copies(chosen, 14.0), true)
    fun front(on: Boolean) {
        val ids = selection
        items { l ->
            val (mine, rest) = l.partition { it.id in ids }
            if (on) rest + mine
            // Not behind the locked sheet of a PDF.
            else rest.indexOfFirst { !it.locked }.let { n -> if (n < 0) rest + mine else rest.take(n) + mine + rest.drop(n) }
        }
    }
    fun lock() { change(chosen) { it.edit { put("locked", true) } }; selection = emptySet(); refresh() }
    fun unlockAll() { change(page.items.filter { it.locked && it.kind != "PDF" && !page.closed(it.layer) }) { it.edit { put("locked", false) } } }
    fun hide() { val on = !chosen.all { it.hidden }; change(chosen) { it.edit { put("hidden", on) } } }
    fun color(hex: String) = change(chosen) { t ->
        if (t.isText) Texts.written(t, Texts.runs(t).map { it.copy(color = hex) }) ?: t.also { say("Die Farbe dieses Textes lässt sich hier nicht ändern.") }
        else t.inked { put("color", hex).put("gradient", false) }
    }
    fun grouped(t: Item) = if (t.group == null) setOf(t.id) else page.items.filter { it.group == t.group && !page.fixed(it) }.map { it.id }.toSet()

    // MARK: Form

    /** Factors for width and height of one object. Its middle stays. */
    fun stretch(w: Double, h: Double) = change(chosen.take(1)) { t -> t.edit { put("sx", t.sx * w).put("sy", t.sy * h) } }
    fun flip(level: Boolean) {
        val m = Box.hull(chosen)?.middle ?: return
        change(chosen) { t ->
            val c = t.box.middle
            t.moved(if (level) 2 * (m.x - c.x) else 0.0, if (level) 0.0 else 2 * (m.y - c.y)).edit { put("angle", -t.angle); if (level) put("sx", -t.sx) else put("sy", -t.sy) }
        }
    }
    fun straighten() = change(chosen) { it.edit { for (k in listOf("angle", "sx", "sy")) remove(k) } }

    // MARK: Text

    private fun update(t: Item, change: (Page, Item) -> Page?): Boolean {
        var saved = false
        return edit { p ->
            val current = p.items.firstOrNull { it.id == t.id && it.kind == t.kind && !p.fixed(it) }
            val next = current?.let { change(p, it) }
            saved = next != null
            next ?: p
        } && saved
    }
    fun replace(t: Item, change: (Item) -> Item?) = update(t) { p, current ->
        change(current)?.let { next -> p.with(p.items.map { if (it === current) next else it }) }
    }
    fun write(t: Item, runs: List<Run>, isNew: Boolean): Boolean {
        val text = runs.joinToString("") { it.text }
        if (isNew) {
            return text.isBlank() || add(listOf(Texts.written(t, runs) ?: return false))
        }
        return update(t) { p, current ->
            // Somebody else wrote here in the meantime.
            if (!current.isText || current.role != t.role || current.value != t.value) return@update null
            if (current.role == "title") {
                val name = text.trim().replace('\n', ' ').take(150)
                return@update Sheets.renamed(p, name.ifEmpty { p.name })
            }
            if (text.isBlank()) return@update p.with(p.items - current)
            val styled = if (current === t) runs else {
                val latest = joined(Texts.runs(current))
                if (latest.any { it.lossy }) return@update null
                if (runs == typed(joined(Texts.runs(t)), Texts.plain(t), text)) typed(latest, Texts.plain(current), text) else runs
            }
            val next = Texts.written(current, styled) ?: return@update null
            p.with(p.items.map { if (it === current) next else it })
        }
    }
}
fun textItem(at: Pt) = Item.make("Text", Box(at.x, at.y, 420.0, 30.0), Ink.base().put("width", 18)) { put("textWidth", 420.0) }
fun formulaItem(text: String, size: Double, at: Pt, from: Item? = null): Item {
    val t = (from?.edit { put("value", text) }) ?: Item.make("Text", Box(at.x, at.y, 10.0, 10.0), Ink.base().put("width", size)) { put("formula", true).put("value", text) }
    val c = from?.box?.middle ?: at
    return Texts.fitted(t).let { it.moved(c.x - it.box.middle.x, c.y - it.box.middle.y) }
}
fun around(at: Pt, w: Double, h: Double, most: Pt? = null): Box {
    val k = if (most == null) 1.0 else 1 / max(1.0, max(w / most.x, h / most.y))
    return Box(at.x - w * k / 2, at.y - h * k / 2, w * k, h * k)
}
