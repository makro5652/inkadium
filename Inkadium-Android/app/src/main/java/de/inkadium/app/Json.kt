package de.inkadium.app

import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import java.util.UUID

/*
 * The documents are the JSON of the Mac and iPad app. Objects are treated as immutable: a change makes a new
 * object that shares everything it does not touch. Fields this app does not know stay in it.
 */
fun JSONObject.copy(): JSONObject = JSONObject().also { n -> for (k in keys()) n.put(k, get(k)) }
inline fun JSONObject.with(change: JSONObject.() -> Unit): JSONObject = copy().apply(change)
fun JSONObject.text(key: String): String? = if (isNull(key)) null else optString(key)
fun JSONObject.obj(key: String): JSONObject? = optJSONObject(key)
fun JSONArray.objects(): List<JSONObject> = (0 until length()).mapNotNull { optJSONObject(it) }
fun JSONArray.strings(): List<String> = (0 until length()).map { optString(it) }
fun array(list: Iterable<Any?>): JSONArray = JSONArray().also { a -> list.forEach { a.put(it) } }
fun pair(a: Double, b: Double): JSONArray = JSONArray().put(short(a)).put(short(b))
fun box(x: Double, y: Double, w: Double, h: Double): JSONArray = JSONArray().put(pair(x, y)).put(pair(w, h))

/** A thousandth of a point is finer than any screen. The apps cannot read a page in which a number is missing. */
fun short(v: Double): Double = if (v.isFinite()) Math.round(v * 1000) / 1000.0 else 0.0

fun newID(): String = UUID.randomUUID().toString().uppercase(Locale.ROOT)
fun String.low(): String = lowercase(Locale.ROOT)
fun String.up(): String = uppercase(Locale.ROOT)

fun same(a: Any?, b: Any?): Boolean {
    if (a === b) return true
    if (a == null || b == null) return false
    if (a is Number && b is Number) return a.toDouble() == b.toDouble()
    if (a is JSONObject && b is JSONObject) return a.length() == b.length() && a.keys().asSequence().all { b.has(it) && same(a.get(it), b.get(it)) }
    if (a is JSONArray && b is JSONArray) return a.length() == b.length() && (0 until a.length()).all { same(a.get(it), b.get(it)) }
    return a == b
}

private fun fields(base: JSONObject?, mine: JSONObject, theirs: JSONObject): JSONObject {
    val r = theirs.copy()
    for (k in (mine.keys().asSequence() + theirs.keys().asSequence()).toSet()) {
        val (b, m, t) = Triple(base?.opt(k), mine.opt(k), theirs.opt(k))
        if (if (base != null) !same(m, b) && same(t, b) else t == null) if (m == null) r.remove(k) else r.put(k, m)
    }
    return r
}

/** Pages of a higher version are only shown. */
const val newest = 4
private fun dynamic(t: JSONObject): Boolean = t.obj("ink")?.let { k -> listOf("scatter", "sizeJitter", "angleJitter", "hueJitter", "tilt").any { !k.isNull(it) } } == true ||
    t.obj("marks")?.let { m -> m.keys().asSequence().any { k -> m.optJSONArray(k)?.objects().orEmpty().any(::dynamic) } } == true

/** With layers, objects follow their order from bottom to top, see Layers.swift. Unknown layers lie on top. */
fun JSONObject.isTape() = optString("role") == "klebeband" && optString("kind") == "Rechteck"

fun <T> arranged(list: List<T>, layers: List<JSONObject>?, layer: (T) -> String?): List<T> {
    if (layers == null && list.none { layer(it) == null }) return list
    val rank = HashMap<String, Int>()
    layers.orEmpty().forEachIndexed { i, l -> rank.putIfAbsent(l.optString("name"), i) }
    val places = list.map { layer(it)?.let { name -> rank[name] ?: (layers?.size ?: 0) } ?: Int.MAX_VALUE }
    return if (places.zipWithNext().all { (a, b) -> a <= b }) list else list.indices.sortedBy { places[it] }.map { list[it] }
}

fun JSONObject.pageVersion(): JSONObject {
    if (optInt("v", 1) > newest) return this
    val page = getJSONObject("page")
    val items = page.optJSONArray("items")?.objects().orEmpty()
    arranged(items, page.optJSONArray("layers")?.objects()) { if (it.isTape()) null else it.text("layer") ?: "Notizen" }.let { if (it !== items) page.put("items", array(it)) }
    val n = page.optInt("sheets", 1)
    if (n <= 1) page.remove("sheets")
    return put("v", if (!page.isNull("layers") || items.any(::dynamic)) 4 else if (n > 1) 3 else if (!page.isNull("parent")) 2 else 1)
}

/** Layers of a page that were changed in both places, by name. Whoever moved them decides on the order. */
private fun joined(b: List<JSONObject>, m: List<JSONObject>, t: List<JSONObject>): List<JSONObject> {
    fun names(l: List<JSONObject>) = l.map { it.optString("name") }
    fun List<JSONObject>.named(n: String) = firstOrNull { it.optString("name") == n }
    val (first, rest) = if (names(b) == names(t)) m to t else t to m
    return (names(first) + names(rest)).distinct().mapNotNull { n ->
        val (old, own, other) = Triple(b.named(n), m.named(n), t.named(n))
        if (own != null && other != null) fields(old, own, other) else (own ?: other).takeUnless { old != null && same(old, it) }
    }
}

class Combined(val body: JSONObject, val clash: Boolean)

/** Two versions of one entry with a common origin, by the same rules as SyncScan.merge of the Mac app. */
fun combine(base: JSONObject?, mine: JSONObject, theirs: JSONObject, kind: String): Combined {
    val body = fields(base, mine, theirs)
    if (kind == "order") {
        val b = base?.optJSONArray("order")?.strings().orEmpty()
        val m = mine.optJSONArray("order")?.strings().orEmpty()
        val r = theirs.optJSONArray("order")?.strings().orEmpty().toMutableList()
        if (b == r) return Combined(body, false)
        m.forEachIndexed { i, id ->
            if (id !in r && id !in b) r.add(if (i > 0) r.indexOf(m[i - 1]).let { if (it < 0) r.size else it + 1 } else r.size, id)
        }
        return Combined(body.put("order", array(r)), false)
    }
    val b = base?.obj(kind)
    val m = mine.obj(kind)
    val t = theirs.obj(kind)
    if (m == null || t == null) return Combined(theirs, m != null)
    val inner = fields(b, m, t)
    var clash = false
    if (kind == "page") {
        fun table(p: JSONObject?) = p?.optJSONArray("items")?.objects().orEmpty().associateBy { it.optString("id") }
        val (bt, mt, tt) = Triple(table(b), table(m), table(t))
        val items = mutableListOf<JSONObject>()
        for ((id, x) in tt) {
            val before = bt[id]
            val own = mt[id]
            if (own == null) {
                // New there, or changed there after it was deleted here.
                if (before == null || !same(before, x)) items += x
            } else if (same(own, x) || same(own, before)) items += x
            else if (same(x, before)) items += own
            else {
                clash = true
                items += x
            }
        }
        for ((id, x) in mt) if (id !in tt && !(id in bt && same(bt[id], x))) items += x
        inner.put("items", array(items))
        val (bl, ml, tl) = Triple(b?.optJSONArray("layers"), m.optJSONArray("layers"), t.optJSONArray("layers"))
        if (ml != null && tl != null && !same(ml, bl) && !same(tl, bl)) inner.put("layers", array(joined(bl?.objects().orEmpty(), ml.objects(), tl.objects())))
        return Combined(body.put("page", inner).pageVersion(), clash)
    }
    return Combined(body.with { put(kind, inner) }, clash)
}
