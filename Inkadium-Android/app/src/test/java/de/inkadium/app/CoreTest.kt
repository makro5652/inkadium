package de.inkadium.app

import android.app.Application
import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.MotionEvent
import androidx.test.core.app.ApplicationProvider
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

object Plain : Safe { override fun close(text: String) = text; override fun open(text: String) = text }

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class CoreTest {
    private val app get() = ApplicationProvider.getApplicationContext<Application>()
    private fun stroke(vararg p: Pt, kind: String = "Stift", width: Double = 4.0) = Item.path(kind, p.toList(), Ink.base().put("width", width).put("enabled", false))
    private fun idle() = shadowOf(android.os.Looper.getMainLooper()).idle()

    @Test fun unknownFieldsSurvive() {
        val body = JSONObject("""{"v":1,"extra":7,"page":{"id":"A","name":"Zelle","kommt":"noch","items":[{"id":"1","kind":"Zukunft","box":[[1,2],[3,4]],"ink":{"width":2,"neu":1},"feld":{"a":[1.25]}}]}}""")
        val p = Page(body)
        assertTrue(same(body, p.json()))
        val q = p.with(p.items.map { it.moved(5.0, 0.0) }).json()
        assertEquals(7, q.getInt("extra"))
        assertEquals("noch", q.getJSONObject("page").getString("kommt"))
        val t = q.getJSONObject("page").getJSONArray("items").getJSONObject(0)
        assertEquals(1.25, t.getJSONObject("feld").getJSONArray("a").getDouble(0), 0.0)
        assertEquals(1, t.getJSONObject("ink").getInt("neu"))
        assertEquals(6.0, t.getJSONArray("box").getJSONArray(0).getDouble(0), 0.0)
    }
    @Test fun eraserSplitsStrokeAndKeepsPlace() {
        val t = stroke(Pt(100.0, 100.0), Pt(200.0, 100.0), Pt(300.0, 100.0))
        val rest = fragments(t, Pt(200.0, 100.0), 10.0)
        assertEquals(2, rest.size)
        assertEquals(98.0, rest[0].bounds.x, 0.01)
        assertEquals(188.0, rest[0].points.last().x + rest[0].box.x, 0.01)
        assertEquals(212.0, rest[1].points.first().x + rest[1].box.x, 0.01)
        // Turned objects too.
        val r = t.around(Pt(200.0, 100.0), Math.PI / 2)
        val two = fragments(r, Pt(200.0, 100.0), 10.0)
        assertEquals(2, two.size)
        assertEquals(200.0, two[0].bounds.middle.x, 0.1)
        assertTrue(fragments(Item.make("Rechteck", Box(0.0, 0.0, 100.0, 50.0)), Pt(50.0, 0.0), 5.0).size == 2)
    }
    @Test fun frameMovesTurnsAndScales() {
        val t = Item.make("Rechteck", Box(100.0, 100.0, 100.0, 60.0))
        val f = Frame(listOf(t), 1.0)
        val big = f.target(t, Frame.Hold(Frame.Grip.Corner, 2), f.corners[2], Pt(f.corners[0].x + 2 * f.rect.w, f.corners[0].y + 2 * f.rect.h))
        assertEquals(200.0, big.bounds.w, 0.01)
        val turned = f.target(t, Frame.Hold(Frame.Grip.Rotate), f.knob, Pt(400.0, 130.0))
        assertEquals(Math.PI / 2, turned.angle, 0.01)
        assertTrue(turned.touches(Pt(150.0, 80.0), 3.0))
    }
    @Test fun textKeepsItsLook() {
        val runs = listOf(Run("Protein", size = 18.0, bold = true), Run("e und Öl – H", size = 18.0), Run("2", size = 18.0, sup = -1), Run("O\nZeile", size = 18.0, color = "DA291C"))
        assertEquals(runs, Rich.read(Rich.write(runs)!!))
        assertEquals("Proteine und Fette", typed(listOf(Run("Proteine")), Run(""), "Proteine und Fette").joinToString("") { it.text })
        val more = typed(runs, Run(""), "Proteins" + runs.joinToString("") { it.text }.drop(7))
        assertEquals("Proteins", more[0].text)
        assertTrue(more[0].bold)
        assertEquals(runs.drop(1), more.drop(1))
        assertNull(Texts.written(textItem(Pt(0.0, 0.0)), listOf(Run("x", lossy = true), Run("y", bold = true, lossy = true))))
        val t = Texts.written(textItem(Pt(10.0, 20.0)), listOf(Run("Kurz", size = 18.0)))!!
        assertTrue(t.j.isNull("rich"))
        assertEquals(10.0, t.box.x, 0.01)
        assertTrue(t.box.w in 30.0..60.0)
    }
    @Test fun formulas() {
        assertTrue(Formula.set("c = n over V", 20.0).height > 40)
        for (bad in listOf("", "n over", "{a", "a ^ b ^ c", "sqrt")) assertThrows(IllegalArgumentException::class.java) { Formula.set(bad, 20.0) }
        Formula.set("matrix{a # b ## c # d} + %alpha sum from{i=0} to n x_i nroot 3 x", 20.0)
    }
    @Test fun combining() {
        fun page(vararg i: Pair<String, String>, name: String = "N") = JSONObject().put("v", 1).put("page", JSONObject().put("name", name).put("items", array(i.map { JSONObject().put("id", it.first).put("value", it.second) })))
        fun ids(b: JSONObject) = b.getJSONObject("page").getJSONArray("items").objects().map { it.getString("id") + it.getString("value") }
        val base = page("a" to "1", "b" to "1")
        combine(base, page("a" to "2", "b" to "1", "m" to "1"), page("a" to "1", "t" to "1", name = "Neu"), "page").let { assertFalse(it.clash); assertEquals(listOf("a2", "t1", "m1"), ids(it.body)); assertEquals("Neu", it.body.getJSONObject("page").getString("name")) }
        combine(base, page("a" to "2", "b" to "1"), page("a" to "3", "b" to "1"), "page").let { assertTrue(it.clash); assertEquals(listOf("a3", "b1"), ids(it.body)) }
    }
    // The same cases in Sync.swift and handbook.test.mjs.
    @Test fun anotherPaperNeverLeavesWritingOutside() {
        fun paged(paper: String, y: Int?) = JSONObject("""{"v":1,"page":{"id":"s","paper":"$paper","items":[${y?.let { """{"id":"a","kind":"Rechteck","box":[[10,$it],[50,20]],"points":[]}""" } ?: ""}]}}""")
        val empty = paged("A4 Hoch", null)
        val turnedThere = paged("A4 Hoch", 750) to paged("A4 Quer", null)
        // Without a common origin the paper of the server counts, so only the second pair leaves something outside.
        for ((from, pair) in listOf(empty to (paged("A4 Quer", null) to paged("A4 Hoch", 750)), empty to turnedThere, null to turnedThere))
            combine(from, pair.first, pair.second, "page").let { assertTrue(it.clash); assertTrue(same(pair.second, it.body)) }
        val fine = combine(empty, paged("A4 Quer", null), paged("A4 Hoch", 100), "page")
        assertFalse(fine.clash)
        assertEquals("A4 Quer", fine.body.getJSONObject("page").getString("paper"))
        assertEquals(1, fine.body.getJSONObject("page").getJSONArray("items").length())
    }
    // The same cases in Sync.swift and handbook.test.mjs.
    @Test fun syncNeverShowsWhatWasHidden() {
        fun t(id: String, layer: String, extra: String = "") = """{"id":"$id","layer":"$layer","kind":"Rechteck","box":[[10,750],[50,20]],"points":[]$extra}"""
        fun page(layer: String, off: String, vararg items: String = arrayOf(t("1", layer), t("2", layer)), paper: String = "A4 Hoch") =
            JSONObject("""{"v":4,"page":{"id":"s","paper":"$paper","items":[${items.joinToString(",")}],"off":[$off],"layers":[{"name":"$layer"}]}}""")
        fun seen(from: JSONObject?, mine: JSONObject, theirs: JSONObject): List<String> {
            val p = combine(from, mine, theirs, "page").body.getJSONObject("page")
            val off = p.optJSONArray("off")?.strings().orEmpty()
            return p.getJSONArray("items").objects().filter { !it.optBoolean("hidden") && it.optString("layer") !in off }.map { it.getString("id") }
        }
        val base = page("X", ""); val hid = page("X", "\"X\""); val renamed = page("Y", "")
        // Hidden here and renamed there, in both orders, with and without a common origin.
        for ((mine, theirs) in listOf(hid to renamed, renamed to hid)) for (from in listOf(base, null)) assertEquals(emptyList<String>(), seen(from, mine, theirs))
        // Moved to a layer with other things: only what was hidden stays hidden.
        fun more(layer: String, off: String) = page("X", off, t("1", layer), t("3", "Z"))
        val a = more("X", "\"X\""); val b = more("Z", "")
        for ((mine, theirs) in listOf(a to b, b to a)) assertEquals(listOf("3"), seen(more("X", ""), mine, theirs))
        // One object hidden here, changed there. And the server version that stays because of the paper.
        val one = page("X", "", t("1", "X"))
        val hidden = page("X", "", t("1", "X", ""","hidden":true""")); val changed = page("X", "", t("1", "X", ""","value":"neu""""))
        for ((mine, theirs) in listOf(hidden to changed, changed to hidden)) assertEquals(emptyList<String>(), seen(one, mine, theirs))
        assertEquals(emptyList<String>(), seen(one, page("X", "\"X\"", paper = "A4 Quer", items = emptyArray()), one))
        // Shown again in one place and untouched in the other: that still counts.
        assertEquals(listOf("1", "2"), seen(hid, page("X", ""), hid))
    }
    private fun layers(vararg l: String) = JSONArray("[" + l.joinToString { if (it.startsWith("{")) it else """{"name":"$it"}""" } + "]")
    private fun rect(x: Double, w: Double, color: String, layer: String?) = Item.make("Rechteck", Box(x, 0.0, w, 100.0), Ink.base().put("width", 1).put("color", color)) { put("fill", color); layer?.let { put("layer", it) } }
    private fun sheet(items: List<Item>, l: JSONArray?) = Page(JSONObject().put("v", 1).put("page", JSONObject().put("id", newID()).put("paper", "A4 Hoch").put("grid", "Blanko").apply { l?.let { put("layers", it) } })).with(items)

    @Test fun layersDecideVersionAndOrder() {
        fun v(p: Page) = p.json().getInt("v")
        val t = stroke(Pt(0.0, 0.0), Pt(50.0, 0.0))
        assertEquals(1, v(sheet(listOf(t), null)))
        assertEquals(4, v(sheet(listOf(t), layers("A")).edit { put("sheets", 2) }))
        assertEquals(4, v(sheet(listOf(t.inked { put("tilt", 0) }), null)))
        assertEquals(1, v(sheet(listOf(t.inked { put("tilt", JSONObject.NULL) }), null)))
        assertEquals(4, v(sheet(listOf(t.edit { put("marks", JSONObject().put("2", array(listOf(t.inked { put("scatter", 0.2) }.j)))) }), null)))
        // The case of LayerTests.swift, and a layer without a place on top.
        val four = listOf("B", "A", null, "B").map { rect(0.0, 9.0, "000000", it) }
        fun order(vararg l: String) = sheet(four, layers(*l)).items.map { x -> four.indexOfFirst { it.id == x.id } }
        assertEquals(listOf(1, 0, 3, 2), order("A", "B"))
        assertEquals(listOf(2, 0, 3, 1), order("Notizen", "B"))
        assertEquals(four, sheet(four, null).items)
        val tape = rect(0.0, 20.0, "FFFF00", "A").edit { put("role", "klebeband") }
        for (styles in listOf(null, layers("A", "B"))) {
            val covered = sheet(listOf(tape) + four, styles)
            assertEquals(tape.id, covered.items.last().id)
            assertEquals(tape.id, covered.stack(covered.items).last().list.last().id)
            assertEquals(tape.id, Page(covered.json()).items.last().id)
        }
        // Everything this app does not know stays, also in pieces of an erased stroke.
        val body = JSONObject("""{"v":4,"extra":7,"page":{"id":"A","name":"Z","layers":[{"name":"A","opacity":0.4,"blend":"Zukunft","neu":[1]}],"items":[{"id":"1","kind":"Stift","layer":"A","box":[[0,0],[100,4]],"points":[[2,2],[98,2]],"ink":{"width":4,"tip":"Kreide","nib":"studio.neu","spacing":0.2,"scatter":0.3,"hueJitter":0.1,"neu":1},"feld":1}]}}""")
        val p = Page(body)
        assertNull(p.readOnly)
        assertTrue(same(body, p.json()))
        assertTrue(p.items[0].isBrush)
        val parts = fragments(p.items[0], Pt(50.0, 2.0), 5.0)
        assertEquals(2, parts.size)
        for (x in parts) { assertTrue(same(p.items[0].ink.j.with { put("enabled", false) }, x.ink.j)); assertEquals("A", x.layer); assertEquals(1, x.j.getInt("feld")) }
        assertNotNull(Page(body.with { put("v", 5) }).readOnly)
    }
    @Test fun layersFromTwoDevices() {
        fun page(items: String, l: JSONArray?) = JSONObject().put("v", 1).put("page", JSONObject().put("items", array(items.map { c -> JSONObject().put("id", "$c").put("layer", if (c in "ax") "A" else "B") })).apply { l?.let { put("layers", it) } }).pageVersion()
        fun ids(b: JSONObject) = b.getJSONObject("page").getJSONArray("items").objects().joinToString("") { it.getString("id") }
        fun got(b: JSONObject) = b.getJSONObject("page").getJSONArray("layers")
        combine(page("ab", null), page("abc", null), page("ab", layers("B", "A")), "page").let { assertFalse(it.clash); assertEquals("bca", ids(it.body)); assertEquals(4, it.body.getInt("v")) }
        val old = page("ab", layers("A", "B", "Alt"))
        val r = combine(old, page("abx", layers("B", """{"name":"A","locked":true}""", "Alt")), page("ab", layers("""{"name":"A","opacity":0.5}""", "B", "Alt")), "page").body
        assertTrue(same(layers("B", """{"name":"A","opacity":0.5,"locked":true}""", "Alt"), got(r)))
        assertEquals("bax", ids(r))
        val s = combine(old, page("ab", layers("B", "A", "Alt")), page("ab", layers("""{"name":"A","opacity":0.5}""", "B", "Neu")), "page").body
        assertTrue(same(layers("""{"name":"A","opacity":0.5}""", "B", "Neu"), got(s)))
    }
    @Test fun hiddenStaysHiddenOnTwoDevices() {
        fun page(off: String, style: String = """{"name":"A"}""", on: String = "A") = JSONObject("""{"v":4,"page":{"items":[{"id":"1","layer":"$on"}],"off":$off,"layers":[$style]}}""")
        fun off(b: String, m: String, t: String) = combine(page(b), page(m), page(t), "page").body.getJSONObject("page").optJSONArray("off")?.strings().orEmpty()
        assertEquals(listOf("B", "A"), off("[]", """["A"]""", """["B"]"""))
        assertEquals(emptyList<String>(), off("""["A","B"]""", """["B"]""", """["A"]"""))
        val c = page("[]", """{"name":"C"}""", "C")
        assertTrue(combine(page("[]"), c, page("[]", """{"name":"A","opacity":0}"""), "page").clash)
        assertTrue(combine(page("[]"), page("""["A"]"""), c, "page").clash)
        assertFalse(combine(page("[]"), c, page("[]"), "page").clash)
    }
    @Test fun lockedLayersStayAsTheyAre() {
        val core = Core(app, Plain)
        val b = core.store.addBook("Ebenen")
        val id = core.store.tree(b).all().single()
        val said = mutableListOf<String>()
        val e = Editor(core.store, core.store.open(id)!!) { said += it }
        val (low, high) = rect(0.0, 50.0, "FF0000", "Unten") to rect(0.0, 50.0, "0000FF", "Oben")
        e.edit { it.edit { put("layers", layers("Unten", "Notizen", """{"name":"Oben","locked":true}""")) }.with(it.items + low + high) }
        // A new object lands in its layer, below the last one.
        assertTrue(e.add(listOf(stroke(Pt(5.0, 5.0), Pt(40.0, 5.0)))))
        assertEquals(listOf("Unten", "Oben"), listOf(e.page.items.first().layer, e.page.items.last().layer))
        assertEquals(1, e.page.items.count { it.layer == "Oben" })
        assertNotEquals(high.id, e.page.hit(Pt(25.0, 50.0), 2.0)!!.id)
        assertFalse(e.replace(high) { it.moved(9.0, 9.0) })
        e.selection = setOf(high.id); e.refresh()
        assertTrue(e.selection.isEmpty())
        e.edit { it.edit { put("layers", layers("Unten", """{"name":"Notizen","locked":true}""", "Oben")) } }
        val n = e.page.items.size
        assertFalse(e.write(textItem(Pt(10.0, 10.0)), listOf(Run("Neu")), true))
        assertTrue(said.single().contains("gesperrt"))
        assertEquals(n, e.page.items.size)
        assertTrue(e.add(listOf(textItem(Pt(10.0, 10.0))), always = true))
        e.undo(); e.undo()
        assertEquals(listOf(low.id, high.id), listOf(e.page.items.first().id, e.page.items.last().id))
        core.store.close()
        assertEquals(4, core.store.body(id)!!.getInt("v"))
    }
    private fun look(p: Page, vararg x: Int): List<List<Int>> {
        val b = Bitmap.createBitmap(300, 100, Bitmap.Config.ARGB_8888).apply { eraseColor(-1) }
        Painter { _, _ -> Picture.Missing }.page(Canvas(b), p, Box(0.0, 0.0, 300.0, 100.0), 1.0)
        return x.map { b.getPixel(it, 50).let { c -> listOf(c shr 16 and 255, c shr 8 and 255, c and 255) } }
    }
    private fun layersLook() {
        val items = listOf(rect(0.0, 100.0, "FF0000", "A"), rect(50.0, 100.0, "0000FF", "B"), rect(60.0, 100.0, "0000FF", "B"))
        fun check(want: List<List<Int>>, l: JSONArray?, off: String? = null) {
            val got = look(sheet(items, l).edit { off?.let { put("off", array(listOf(it))) } }, 25, 75, 125, 200)
            assertTrue("$l: $got", got.flatten().zip(want.flatten()).all { (a, b) -> kotlin.math.abs(a - b) <= 2 })
        }
        val (r, b, w) = listOf(listOf(255, 0, 0), listOf(0, 0, 255), listOf(255, 255, 255))
        check(listOf(r, b, b, w), null)
        check(listOf(r, b, b, w), layers("A", "B"))
        // Two objects of a layer do not add up.
        check(listOf(r, listOf(127, 0, 128), listOf(127, 127, 255), w), layers("A", """{"name":"B","opacity":0.5}"""))
        check(listOf(r, listOf(0, 0, 0), b, w), layers("A", """{"name":"B","blend":"Multiplizieren"}"""))
        check(listOf(r, listOf(127, 0, 0), listOf(127, 127, 255), w), layers("A", """{"name":"B","blend":"Multiplizieren","opacity":0.5}"""))
        check(listOf(r, listOf(255, 0, 255), w, w), layers("A", """{"name":"B","blend":"Negativ multiplizieren"}"""))
        check(listOf(r, listOf(0, 0, 0), b, w), layers("A", """{"name":"B","blend":"Abdunkeln"}"""))
        check(listOf(r, b, b, w), layers("A", """{"name":"B","blend":"Zukunft"}"""))
        check(listOf(r, b, w, w), layers("A", """{"name":"B","clip":true}"""))
        check(listOf(w, w, w, w), layers("A", """{"name":"B","clip":true}"""), off = "A")
        check(listOf(r, listOf(0, 0, 0), w, w), layers("A", """{"name":"B","clip":true,"blend":"Multiplizieren"}"""))
        // What is limited belongs to the picture of the layer below, as in the app.
        check(listOf(listOf(255, 127, 127), listOf(127, 127, 255), w, w), layers("""{"name":"A","opacity":0.5}""", """{"name":"B","clip":true}"""))
        // A faded layer of highlighters is seen and still leaves black black.
        val mark = stroke(Pt(0.0, 50.0), Pt(300.0, 50.0)).edit { put("kind", "Textmarker"); put("layer", "B"); getJSONObject("ink").put("color", "FFFF00").put("width", 30) }
        val (dark, light) = look(sheet(listOf(rect(0.0, 100.0, "000000", "A"), mark), layers("A", """{"name":"B","opacity":0.5}""")), 25, 200)
        assertTrue("$dark $light", dark.all { it <= 2 } && light[0] >= 253 && light[1] >= 253 && light[2] in 190..204)
    }
    @Test fun layersAreDrawn() = layersLook()
    @Test @Config(sdk = [28]) fun layersAreDrawnBeforeAndroid10() = layersLook()
    private val brushes = listOf("Tusche", "Bandzug", "Doppelspur", "Borsten", "Kohle", "Kreide", "Lasur", "Airbrush", "Sprühfarbe", "Perlen", "Striche", "Sterne", "Kreuze", "Schraffur", "Licht", "Welle").map { it to "studio" } +
        listOf("Kohle bleistift6b", "Kreide buntstift", "Kohle kohleweich", "Kreide roetel", "Tusche tuschpinsel", "Tusche gelstift", "Bandzug spitzfeder", "Borsten trockenpinsel", "Borsten gouache", "Borsten oel", "Lasur aquarellnass",
            "Kreide pastell", "Sprühfarbe schwamm", "Sprühfarbe farbspritzer", "Airbrush rauch", "Sprühfarbe halbton", "Licht neon", "Sterne glitzer", "Schraffur kreuzschraffur", "Sterne blaetter", "Schraffur gras", "Doppelspur kontur").map { it.split(" ").let { (tip, name) -> tip to "studio.$name" } }
    private fun wave(tip: String, nib: String, change: JSONObject.() -> Unit = {}) = Item.path("Stift", List(91) { (it * 4 + 20.0).let { x -> Pt(x, 60 + 22 * kotlin.math.sin(x / 38)) } },
        Ink.base().put("color", "205080").put("width", 16).put("smooth", 0).put("tip", tip).put("nib", nib).put("spacing", 0.3).put("texture", 0.58).apply(change), List(91) { 0.75 + 0.4 * kotlin.math.sin(it / 9.0) })
    private fun drawn(vararg items: Item) = Bitmap.createBitmap(800, 240, Bitmap.Config.ARGB_8888).let { b ->
        b.eraseColor(-1)
        val c = Canvas(b).apply { scale(2f, 2f) }
        val p = Painter { _, _ -> Picture.Missing }
        items.forEach { p.item(c, it) }
        IntArray(800 * 240).also { b.getPixels(it, 0, 800, 0, 0, 800, 240) }
    }
    /** Blocks of 8 pixels with another tone. Single grains do not count. */
    private fun differing(a: IntArray, b: IntArray): Int {
        fun tones(a: IntArray) = IntArray(9000).also { t -> a.forEachIndexed { i, c -> for (k in 0..2) t[(i / 6400 * 100 + i % 800 / 8) * 3 + k] += c shr k * 8 and 255 } }
        val (s, t) = tones(a) to tones(b)
        return (0 until 3000).count { i -> (0..2).any { kotlin.math.abs(s[i * 3 + it] - t[i * 3 + it]) > 768 } }
    }
    @Test fun studioBrushes() {
        val times = mutableListOf<String>()
        for ((tip, nib) in brushes) {
            val start = System.nanoTime()
            val a = drawn(wave(tip, nib))
            times += "$tip $nib ${(System.nanoTime() - start) / 1000000}"
            assertTrue("$nib $tip", a.any { it and 255 < 215 })
            assertArrayEquals(a, drawn(wave(tip, nib)))
            if (nib == "studio") continue
            val plain = drawn(wave(tip, "studio"))
            assertTrue("$nib ${differing(a, plain)}", differing(a, plain) >= 20)
            assertArrayEquals(plain, drawn(wave(tip, "studio.gibtesnicht")))
            assertEquals("Welle", wave("Welle", nib).ink.brush)
            // What lies away from the cut stays as it was.
            val t = wave(tip, nib)
            val parts = fragments(t, Pt(200.0, 60 + 22 * kotlin.math.sin(200 / 38.0)), 6.0)
            val b = drawn(*parts.toTypedArray())
            assertEquals(nib, 2, parts.size)
            val off = a.indices.count { i -> kotlin.math.abs(i % 800 / 2 - 200) >= 42 && (0..2).any { k -> kotlin.math.abs((a[i] shr k * 8 and 255) - (b[i] shr k * 8 and 255)) > 64 } }
            assertTrue("$nib: $off Bildpunkte", off <= 12)
        }
        println("Pinsel in ms: $times")
        for (key in listOf("scatter", "sizeJitter", "angleJitter")) assertTrue(key, differing(drawn(wave("Schraffur", "studio.gras")), drawn(wave("Schraffur", "studio.gras") { put(key, 1) })) >= 20)
        System.getenv("PINSELBILD")?.let { file ->
            val b = Bitmap.createBitmap(3200, 2400, Bitmap.Config.ARGB_8888)
            brushes.forEachIndexed { i, (tip, nib) -> b.setPixels(drawn(wave(tip, nib) { put("width", 22) }), 0, 800, i % 4 * 800, i / 4 * 240, 800, 240) }
            File(file).outputStream().use { b.compress(Bitmap.CompressFormat.PNG, 100, it) }
        }
    }
    @Test fun tiltedStrokesAreWider() {
        fun flat(force: Double, change: JSONObject.() -> Unit) = Item.path("Stift", List(11) { Pt(it * 20.0, 0.0) }, Ink.base().put("width", 10).put("smooth", 0).put("tip", "Kohle").apply(change), List(11) { force })
        fun tall(t: Item) = drawn(t.moved(0.0, 60.0)).let { a -> (0 until 240).count { a[it * 800 + 200] != -1 } / 2.0 }
        val (wide, old) = flat(3.6) { put("tilt", 1) } to flat(3.6) {}
        assertEquals(61.2, wide.box.h, 0.01)
        assertEquals(17.0, old.box.h, 0.01)
        assertEquals(36.0, tall(wide), 3.0)
        assertEquals(15.0, tall(old), 2.0)
        assertTrue(wide.touches(Pt(100.0, 15.0), 1.0) && !old.touches(Pt(100.0, 15.0), 1.0))
        assertEquals(listOf(2, 1), listOf(wide, old).map { fragments(it, Pt(100.0, 15.0), 4.0).size })
    }
    @Test fun notebooksOnTheDevice() {
        val s = Store(app)
        val b = s.addBook("Biologie")
        val a = s.addNode(b, b, "Abschnitt", "Zelle")
        val p = s.addPage(b, a, "Membran")
        val q = s.addPage(b, a, "Kern", after = null)
        assertEquals(listOf(p, q), s.tree(b).pages(a))
        s.shift(q, -1)
        assertEquals(listOf(q, p), s.tree(b).pages(a))
        val live = s.open(p)!!
        s.commit(live) { it.with(it.items + stroke(Pt(1.0, 1.0), Pt(9.0, 9.0))) }
        s.rename(p, "Biomembran")
        s.close()
        // Everything is still there after a new start.
        val n = Store(app)
        assertEquals("Biomembran", n.title(p))
        assertEquals(3, n.page(p)!!.items.size)
        assertEquals("Biomembran", n.page(p)!!.items.first { it.role == "title" }.value)
        n.remove(a)
        assertEquals(1, n.tree(b).all().size)
        n.restore(n.archive().single())
        assertEquals(listOf(q, p), n.tree(b).pages(a))
        // Larger than Android hands over at once, and hard to compress.
        val random = java.util.Random(1)
        val big = String(CharArray(6_000_000) { ('!'.code + random.nextInt(90)).toChar() })
        val l = n.open(p)!!
        n.commit(l) { it.with(it.items + textItem(Pt(0.0, 0.0)).edit { put("value", big) }) }
        n.close()
        assertEquals(big, Store(app).page(p)!!.items.last().value)
    }
    @Test fun undoKeepsWhatArrived() {
        val s = Store(app)
        val p = s.addPage(s.addBook("X").also { }, "x", null)
        val e = Editor(s, s.open(p)!!) {}
        e.add(listOf(stroke(Pt(1.0, 1.0), Pt(5.0, 5.0))))
        val mine = e.page.items.last().id
        val other = stroke(Pt(9.0, 9.0), Pt(5.0, 5.0))
        s.commit(e.live) { it.with(it.items + other) }
        e.undo()
        assertEquals(listOf(other.id), e.page.items.drop(2).map { it.id })
        e.undo(true)
        assertTrue(e.page.items.any { it.id == mine } && e.page.items.any { it.id == other.id })
    }

    private fun Store.sentBook(book: String) {
        link(book, 1)
        outgoing(book).forEach { sent(out(it)!!, 1) }
    }
    @Test fun movedPageSurvivesOldDeletion() {
        val s = Store(app)
        val a = s.addBook("A")
        val b = s.addBook("B")
        val id = s.tree(a).all().single()
        val remote = s.page(id)!!.edit { put("node", b.up()) }.json()
        s.rename(id, "Lokal")
        assertTrue(s.take(b, id, "page", 1, remote, JSONArray()))
        s.take(a, id, "page", 9, null, JSONArray())
        assertEquals(b, s.entry(id)!!.book)
        assertTrue(same(remote, s.body(id)))
        assertTrue(s.tree(b).all().any { s.title(it).startsWith("Lokal ·") })
        val sameID = s.addPage(a, a, "Gleich")
        assertFalse(s.take(b, sameID, "page", 1, s.body(sameID), JSONArray()))
        assertEquals(4, s.tree(b).all().size)
    }
    @Test fun strokeDuringFlushSurvivesPull() {
        val s = Store(app)
        val b = s.addBook("A")
        s.sentBook(b)
        val l = s.open(s.tree(b).all().single())!!
        val remote = l.page.edit { put("name", "Mac") }
        val items = l.page.items
        val stroke = stroke(Pt(0.0, 0.0), Pt(4.0, 4.0))
        // Reading the first item during serialization simulates a concurrent stroke.
        val during = object : AbstractList<Item>() {
            override val size = items.size
            override fun get(index: Int): Item {
                if (index == 0) s.commit(l) { it.with(items + stroke) }
                return items[index]
            }
        }
        l.ref.set(l.page.with(during))
        s.take(b, l.id, "page", 2, remote.json(), JSONArray())
        assertEquals("Mac", l.page.name)
        assertEquals(stroke.id, l.page.items.last().id)
        assertSame(l.page, l.saved)
    }
    @Test fun deletedContainersKeepOnlyUsedBranches() {
        val s = Store(app)
        val b = s.addBook("A")
        val empty = s.addNode(b, b, "Ordner", "Leer")
        val folder = s.addNode(b, b, "Ordner", "Bleibt")
        val page = s.tree(b).all().single()
        s.move(page, folder)
        s.sentBook(b)
        s.star(page)
        s.take(b, page, "page", 2, null, JSONArray())
        for (id in listOf(empty, folder, b)) s.take(b, id, "node", 2, null, JSONArray())
        assertNull(s.entry(empty))
        assertEquals(b, s.library().single().id)
        assertEquals(listOf(page), s.tree(b).pages(folder))
        assertTrue(s.outgoing(b).map { it.id }.containsAll(listOf(page, folder, b)))
    }
    @Test fun signOutChecksAgainAfterPreparing() {
        val c = Core(app, Plain)
        val s = c.store
        val b = s.addBook("A")
        s.sentBook(b)
        val l = s.open(s.tree(b).all().single())!!
        c.sync.leaves = {
            s.commit(l) { it.edit { put("name", "Neu") } }
            val tidy = { fail("Abmeldung trotz Änderung") }
            tidy
        }
        assertThrows(java.io.IOException::class.java) { c.sync.signOut() }
        assertEquals("Neu", s.title(l.id))
        assertTrue(s.unsaved())
    }
    @Test fun unreadableCourseWorkStopsSigningOut() {
        val c = Core(app, Plain)
        val dir = File(app.filesDir, "kurse").apply { mkdirs() }
        val broken = File(dir, "-a1.json.gz").apply { writeText("kein gzip") }
        assertNull(c.courses.kept("fehlt"))
        assertThrows(Unreadable::class.java) { c.courses.kept("a1") }
        assertFalse(c.courses.unsent())
        assertThrows(Unreadable::class.java) { c.sync.leaves() }
        assertTrue(broken.exists())
        c.courses.unreadable().forEach(c.courses::setAside)
        c.sync.leaves().invoke()
        assertFalse(dir.exists())
        assertEquals("kein gzip", File(app.filesDir, "kurse-beiseite").listFiles()!!.single().readText())
    }
    @Test fun severalSheetsStayEditable() {
        val s = Store(app)
        val b = s.addBook("A")
        val parent = s.tree(b).all().single()
        val p = Sheets.make(b, "Lang", "A4 Hoch").edit { put("parent", parent.up()); put("sheets", 2); put("extra", 7) }
        s.take(b, p.id, "page", 1, p.json(), JSONArray())
        s.star(p.id)
        s.rename(p.id, "Neu")
        s.move(p.id, b)
        val e = Editor(s, s.open(p.id)!!) {}
        assertNull(e.page.readOnly)
        val y = p.rect(1).y
        val line = stroke(Pt(20.0, y - 20), Pt(20.0, y + 20))
        e.add(listOf(line))
        assertEquals(line.id, e.page.hit(Pt(20.0, y + 10), 2.0)?.id)
        e.undo()
        assertFalse(e.page.items.any { it.id == line.id })
        e.undo(true)
        s.close()
        val body = s.body(p.id)!!
        assertEquals(3, body.getInt("v"))
        assertEquals(7, Page(body).j.getInt("extra"))
        val merged = Page(combine(p.json(), body, p.edit { put("grid", "Karos") }.json(), "page").body)
        assertEquals(2, merged.count)
        assertEquals("Karos", merged.grid)
        assertEquals(line.id, merged.items.last().id)
    }

    @Test fun changePaperBySheet() {
        val p = Sheets.make("b", "A").with(listOf(textItem(Pt(50.0, 950.0)))).edit { put("parent", "P") }
        val tall = p.setPaper("A4 Hoch")!!
        assertEquals(2, tall.count)
        val wide = tall.setPaper("A4 Quer")!!
        assertEquals(tall.items.single().box.y - tall.rect(1).y, wide.items.single().box.y - wide.rect(1).y, 0.001)
        val free = wide.setPaper("Endlos")!!
        // Endless paper keeps the number of sheets for the way back.
        assertEquals(2, free.j.getInt("sheets"))
        assertEquals(3, free.json().getInt("v"))
        assertEquals(1, free.edit { remove("parent"); remove("sheets") }.json().getInt("v"))
        assertEquals(2, free.with(emptyList()).setPaper("A4 Hoch")!!.count)
    }

    @Test fun anotherPaperOnlyIfAllStaysOnTheSheets() {
        fun at(paper: String, x: Double, y: Double) = Sheets.make("b", "A", paper).let { it.with(it.items + textItem(Pt(x, y))) }
        // Beside the paper, beyond the last possible sheet, over the edge between two sheets.
        assertNull(at("Endlos", -50.0, 200.0).setPaper("A4 Hoch"))
        assertNull(at("Endlos", 700.0, 200.0).setPaper("A4 Hoch"))
        assertNull(at("Endlos", 40.0, 100000.0).setPaper("A4 Hoch"))
        assertNull(at("A4 Quer", 700.0, 200.0).setPaper("A4 Hoch"))
        assertNull(at("A4 Hoch", 40.0, 700.0).edit { put("sheets", 2) }.setPaper("A4 Quer"))
        // A single sheet grows downwards, nothing is there to be covered.
        assertEquals(2, at("A4 Hoch", 40.0, 700.0).setPaper("A4 Quer")!!.count)
        // A frame and what it shows go the same way, or nothing changes.
        val framed = Sheets.make("b", "A", "A4 Hoch").edit { put("sheets", 2) }
        assertNull(framed.with(listOf(Item.make("Druckrahmen", Box(0.0, 500.0, 500.0, 400.0)), textItem(Pt(40.0, 850.0)))).setPaper("A4 Quer"))
        // The title is narrowed instead of standing in the way, the date gets out of its way.
        val long = Sheets.make("b", "Ein ziemlich langer Titel, der im Hochformat zwei Zeilen braucht", "A4 Quer")
        val narrow = long.setPaper("A4 Hoch")!!
        val (title, date) = narrow.items.first { it.role == "title" } to narrow.items.first { it.role == "date" }
        assertTrue(narrow.onSheets && title.box.r <= 595.5 && date.box.y >= title.box.b)
    }

    @Test fun pdfPlacementAndText() {
        val high = Pt(100.0, 200.0)
        val wide = Pt(300.0, 200.0)
        val pdf = PdfImport("x.pdf", listOf(wide, high, high), listOf("A", "B", "C"))
        val p = pdf.pages("b", "X").single()
        assertEquals("X", p.name)
        assertEquals("A4 Hoch", p.paper)
        assertEquals("A\nB\nC", p.j.getString("pdfText"))
        assertEquals(3, p.count)
        p.items.forEachIndexed { i, t ->
            assertTrue(t.locked)
            assertEquals(i + 1, t.index)
            assertEquals(p.rect(i).middle.y, t.box.middle.y, 0.001)
            assertTrue(t.box.w <= p.rect(i).w + 0.001 && t.box.h <= p.rect(i).h + 0.001)
        }
        val list = pdf.pages("b", "X", true)
        assertEquals(3, list.size)
        assertTrue(list.all { !it.j.has("sheets") && it.items.single().box.y < it.rect(0).h })
        assertEquals("B", list[1].j.getString("pdfText"))
        assertEquals("A4 Quer", PdfImport("x.pdf", listOf(wide, high), listOf("", "")).pages("b", "X").single().paper)
    }

    @Test fun longPageFitsWidthAndShowsBoundary() {
        val c = Core(app, Plain)
        val b = c.store.addBook("A")
        val p = Sheets.make(b, "Lang", "A4 Quer").edit { put("sheets", 100) }
        val id = c.store.addSheets(b, c.store.tree(b).all().single(), listOf(p))
        val views = mutableMapOf<String, SheetView.View3>()
        val view = SheetView(app, Editor(c.store, c.store.open(id)!!) {}, c.media, views)
        view.layout(0, 0, 600, 600)
        val v = views.getValue(id)
        assertTrue(v.y > 0 && v.z * p.area.w > 500)
        val bitmap = Bitmap.createBitmap(600, 600, Bitmap.Config.ARGB_8888)
        view.draw(Canvas(bitmap))
        val y = (v.y + v.z * p.rect(1).y).toInt()
        assertTrue((y - 1..y + 1).any { bitmap.getPixel(300, it) != -1 })
    }

    @Test fun tapeOpensAndClosesWithoutChangingThePage() {
        val tape = Item.make("Rechteck", Box(100.0, 100.0, 200.0, 40.0), Ink.base().put("color", "F2C14E").put("width", 1)) { put("fill", "F2C14E").put("role", "klebeband").put("layer", "Klebeband") }
        val page = Sheets.make("X", "Lösung", "A4 Hoch", "Blanko").with(listOf(tape))
        fun centre(peeled: Set<String>) = Bitmap.createBitmap(400, 200, Bitmap.Config.ARGB_8888).let { b ->
            Painter { _, _ -> Picture.Missing }.page(Canvas(b), page, Box(0.0, 0.0, 400.0, 200.0), 1.0, peeled = peeled)
            b.getPixel(200, 120)
        }
        assertEquals(0xFFF2C14E.toInt(), centre(emptySet()))
        assertEquals(-1, centre(setOf(tape.id)))
        val c = Core(app, Plain)
        val b = c.store.addBook("A")
        val id = c.store.addSheets(b, c.store.tree(b).all().single(), listOf(page))
        val editor = Editor(c.store, c.store.open(id)!!) {}
        val view = SheetView(app, editor, c.media, mutableMapOf())
        val before = editor.page
        val middle = editor.page.items.single().box.middle
        assertFalse(view.tap(Pt(1.0, 1.0)))
        assertTrue(view.tap(middle))
        assertEquals(1, view.peeled.size)
        assertTrue(view.tap(middle))
        assertTrue(view.peeled.isEmpty())
        assertSame(before, editor.page)
    }

    @Test fun openTapeLetsThroughToWhatLiesBelow() {
        val tape = Item.make("Rechteck", Box(100.0, 100.0, 200.0, 40.0), Ink.base().put("color", "F2C14E").put("width", 1)) { put("fill", "F2C14E").put("role", "klebeband").put("layer", "Klebeband") }
        val link = Item.make("Link", Box(180.0, 105.0, 60.0, 30.0)) { put("value", "https://example.org") }
        val page = Sheets.make("X", "Lösung", "A4 Hoch", "Blanko").with(listOf(stroke(Pt(50.0, 120.0), Pt(350.0, 120.0)), link, tape))
        val c = Core(app, Plain)
        val b = c.store.addBook("A")
        val id = c.store.addSheets(b, c.store.tree(b).all().single(), listOf(page))
        val editor = Editor(c.store, c.store.open(id)!!) {}
        val views = mutableMapOf<String, SheetView.View3>()
        val view = SheetView(app, editor, c.media, views)
        view.layout(0, 0, 600, 600)
        val opened = mutableListOf<String>()
        view.open = { t, _ -> opened += t.kind }
        fun touch(x: Double, y: Double, rest: Long = 500) {
            val v = views.getValue(id)
            val down = android.os.SystemClock.uptimeMillis()
            for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
                MotionEvent.obtain(down, down, action, (x * v.z + v.x).toFloat(), (y * v.z + v.y).toFloat(), 0).let { view.dispatchTouchEvent(it); it.recycle() }
            }
            // Long enough that the next one is no double tap.
            shadowOf(android.os.Looper.getMainLooper()).idleFor(java.time.Duration.ofMillis(rest))
        }
        fun strokes() = editor.page.items.filter { it.kind == "Stift" }

        editor.tool = Tool.Eraser
        val before = editor.page
        touch(130.0, 120.0)
        assertSame("Unter geschlossenem Band wird nichts radiert", before, editor.page)
        editor.tool = Tool.Hand
        touch(210.0, 120.0)
        assertEquals(1, view.peeled.size)
        assertTrue("Der Tipp gehörte dem Band", opened.isEmpty())
        touch(210.0, 120.0)
        assertEquals(listOf("Link"), opened)
        assertEquals("Das Band bleibt offen", 1, view.peeled.size)
        editor.tool = Tool.Select
        opened.clear()
        editor.selection = emptySet()
        for (n in 1..2) touch(210.0, 120.0, 100)
        assertEquals(listOf("Link"), opened)
        editor.tool = Tool.Eraser
        touch(130.0, 120.0)
        assertTrue("Unter offenem Band wird radiert", strokes().size != 1 || strokes()[0] !== before.items.first { it.kind == "Stift" })
        assertEquals("Das Band selbst bleibt", 1, editor.page.items.count { it.tape })
        editor.tool = Tool.Hand
        touch(150.0, 101.0)
        assertTrue("Am Rand schließt es", view.peeled.isEmpty())
        touch(130.0, 120.0)
        touch(130.0, 120.0)
        assertTrue("Wo nichts darunter liegt, auch in der Mitte", view.peeled.isEmpty())
    }

    @Test fun signingOutKeepsCourseWorkOfOtherAccounts() {
        val c = Core(app, Plain)
        c.courses.keep("sent", de.inkadium.app.Work(JSONObject(), emptyList(), emptyList(), "1", false))
        val dir = File(app.filesDir, "kurse")
        val other = File(dir, "frueher-b2.json.gz").apply { writeText("ungesendet") }
        c.sync.leaves().invoke()
        assertEquals(listOf(other.name), dir.list()!!.toList())
        assertEquals("ungesendet", other.readText())
    }

    @Test fun firstSheetAndOutput() {
        val c = Core(app, Plain)
        val b = c.store.addBook("A")
        val id = c.store.tree(b).all().single()
        val p = Sheets.make(b, "Lang", "A4 Quer", "Blanko").with(emptyList()).edit { put("sheets", 100); put("tint", "ABCDEF") }
        assertEquals(p.rect(0).h * 100, p.area.h, 0.001)
        val bitmap = Bitmap.createBitmap(80, 80, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap).apply { translate(0f, -p.rect(99).y.toFloat()) }
        Painter { _, _ -> Picture.Missing }.page(canvas, p, p.rect(99), 1.0, plain = true)
        assertEquals(0xFFABCDEF.toInt(), bitmap.getPixel(10, 14))
        val next = c.store.addSheets(b, id, listOf(p.edit { put("sheets", 2) }))
        assertEquals(2, c.store.page(next)!!.count)
    }

    @Test fun newerSubpageBlocksMoveAndStar() {
        val s = Store(app)
        val b = s.addBook("A")
        val folder = s.addNode(b, b, "Ordner", "Ziel")
        val id = s.tree(b).all().single()
        val sub = Sheets.make(b, "Neu").edit { put("parent", id.up()) }
        val body = sub.json().put("v", 5).put("unknown", 4)
        assertTrue(same(body, Page(body).json()))
        s.take(b, sub.id, "page", 1, body, JSONArray())
        assertThrows(IllegalStateException::class.java) { s.star(sub.id) }
        assertThrows(IllegalStateException::class.java) { s.rename(sub.id, "Anders") }
        assertThrows(IllegalStateException::class.java) { s.move(sub.id, folder) }
        assertThrows(IllegalStateException::class.java) { s.move(id, folder) }
        assertEquals(b, s.tree(b).home(id))
        assertTrue(same(body, s.body(sub.id)))
    }
    @Test fun orderKeepsBothExtensions() {
        val base = JSONObject().put("order", array(listOf("a")))
        val mine = base.with { put("order", array(listOf("b", "a"))); put("local", 1) }
        val result = combine(base, mine, base.with { put("other", 2) }, "order").body
        assertTrue(same(mine.with { put("other", 2) }, result))
    }
    @Test fun undoOrderRespectsRemoteReordering() {
        val s = Store(app)
        val e = Editor(s, s.open(s.tree(s.addBook("A")).all().single())!!) {}
        val initial = e.page.items
        e.selection = setOf(initial.first().id)
        e.front(true)
        val extra = textItem(Pt(1.0, 2.0))
        s.commit(e.live) { it.with(it.items + extra) }
        e.undo()
        assertEquals((initial + extra).map { it.id }, e.page.items.map { it.id })
        e.undo(true)
        s.commit(e.live) { it.with(it.items.reversed()) }
        val remote = e.page.items.map { it.id }
        e.undo()
        assertEquals(remote, e.page.items.map { it.id })
    }
    @Test fun dialogsUseCurrentObjects() {
        val s = Store(app)
        val e = Editor(s, s.open(s.tree(s.addBook("A")).all().single())!!) {}
        val table = Item.make("Tabelle", Box(0.0, 0.0, 100.0, 50.0))
        val text = textItem(Pt(1.0, 2.0))
        val term = formulaItem("x", 12.0, Pt(3.0, 4.0))
        e.add(listOf(table, text, term))
        e.replace(table) { Grid.of(it).written(it, table, 0, 1, "Mac") }
        assertTrue(e.replace(table) { Grid.of(it).written(it, table, 0, 0, "Hier") })
        assertFalse(e.replace(table) { Grid.of(it).written(it, table, 10, 0, "Weg") })
        assertFalse(e.replace(table) { Grid.of(it).written(it, table, 0, 1, "Alt") })
        assertEquals("Mac", Grid.of(e.page.items.first { it.id == table.id }).cells[0][1].value)
        e.change(listOf(text, term)) { it.edit { put("extra", 7) } }
        assertTrue(e.write(text, listOf(Texts.plain(text).copy(text = "Neu")), false))
        assertTrue(e.replace(term) { formulaItem("y", it.ink.width, it.box.middle, it) })
        assertTrue(e.page.items.takeLast(2).all { it.j.getInt("extra") == 7 })
        assertFalse(e.write(text, emptyList(), false))
        assertEquals("Neu", e.page.items.first { it.id == text.id }.value)
        e.items { emptyList() }
        assertFalse(e.write(text, listOf(Run("Neu")), false))
        assertFalse(e.replace(term) { it })
    }
    @Test fun deletingTwiceQueuesOneRemoval() {
        val c = Core(app, Plain)
        val b = c.store.addBook("A")
        c.go(Place.Pages(b))
        c.deleteBook(b)
        c.deleteBook(b)
        val done = java.util.concurrent.CountDownLatch(1)
        c.sync.run({ done.countDown() }) {}
        assertTrue(done.await(2, java.util.concurrent.TimeUnit.SECONDS))
        idle()
        assertNull(c.note)
        assertEquals(Place.Library, c.path.last())
        assertEquals(1, c.store.archive().size)
    }

    // MARK: Against the real server

    private val address = System.getenv("INKADIUM_TEST")
    private inner class Other {
        var cookie = ""
        fun call(op: String, data: JSONObject = JSONObject()): JSONObject {
            val c = URL("$address/api").openConnection() as HttpURLConnection
            c.requestMethod = "POST"; c.doOutput = true
            c.setRequestProperty("X-Inkadium", "1"); c.setRequestProperty("Content-Type", "application/json"); c.setRequestProperty("Cookie", cookie)
            c.outputStream.use { it.write(data.put("op", op).put("api", 2).toString().toByteArray()) }
            if (c.responseCode != 200) throw AssertionError(op + String(c.errorStream.readBytes()))
            c.headerFields["Set-Cookie"]?.firstOrNull { it.startsWith("nw=") }?.let { cookie = it.substringBefore(';') }
            return JSONObject(String(c.inputStream.readBytes()))
        }
        fun rows(book: String): Map<String, JSONObject> {
            val born = call("books").getJSONArray("books").objects().first { it.getString("id") == book }.let { call("bookOn", JSONObject().put("book", book).put("title", "x")).getLong("born") }
            return call("pull", JSONObject().put("books", JSONArray().put(JSONObject().put("id", book).put("since", 0).put("born", born)))).getJSONArray("books").objects().flatMap { it.getJSONArray("entries").objects() }.associateBy { it.getString("id") }
        }
        fun write(book: String, id: String, change: (JSONObject) -> JSONObject?) {
            val row = rows(book).getValue(id)
            val born = call("bookOn", JSONObject().put("book", book).put("title", "x")).getLong("born")
            val r = call("push", JSONObject().put("book", book).put("born", born).put("entries", JSONArray().put(JSONObject().put("id", id).put("kind", row.getString("kind")).put("base", row.getLong("rev")).put("files", row.getJSONArray("files")).put("body", change(JSONObject(row.getString("body")))?.toString() ?: JSONObject.NULL))))
            assertFalse(r.toString(), r.getJSONArray("results").getJSONObject(0).optBoolean("conflict"))
        }
    }
    @Test fun picturesAreCutAndStretched() {
        val t = Item.make("Bild", Box(100.0, 100.0, 200.0, 100.0)) { put("sx", 2.0).put("angle", 0.5) }
        val c = t.cropped(Box(0.5, 0.0, 0.5, 0.5))
        assertEquals(100.0, c.box.w, 0.01); assertEquals(50.0, c.box.h, 0.01)
        // What stays visible keeps its place.
        val (a, b) = t.turn(Pt(250.0, 125.0)) to c.turn(c.box.middle)
        assertEquals(a.x, b.x, 0.01); assertEquals(a.y, b.y, 0.01)
        val whole = c.cropped(Box(0.0, 0.0, 1.0, 1.0))
        assertTrue(whole.j.isNull("crop")); assertEquals(100.0, whole.box.x, 0.01); assertEquals(200.0, whole.box.w, 0.01)
        // The right grip pulls only the width, the left side stays.
        val r = Item.make("Bild", Box(100.0, 100.0, 200.0, 100.0))
        val f = Frame(listOf(r), 1.0)
        val e = f.edges[1]
        assertEquals(Frame.Grip.Edge, f.grip(e, 1.0)!!.grip)
        val n = f.target(r, Frame.Hold(Frame.Grip.Edge, 1), e, Pt(e.x + f.rect.w, e.y))
        assertEquals(2.0, n.sx, 0.01); assertEquals(1.0, n.sy, 0.0); assertEquals(100.0, n.bounds.x, 4.0)
        assertEquals(0.5, cropDrag(Box(0.0, 0.0, 1.0, 1.0), -1, 0, 0.5, 0.3).x, 1e-9)
        assertEquals(0.05, cropDrag(Box(0.0, 0.0, 1.0, 1.0), 1, 0, -3.0, 0.0).w, 1e-9)
    }
    @Test fun restingMakesShapes() {
        fun kind(vararg p: Pt) = Shapes.found(stroke(*p))
        assertEquals("Linie", kind(Pt(0.0, 0.0), Pt(50.0, 0.5), Pt(100.0, 0.0), Pt(200.0, 0.0))!!.kind)
        val circle = Array(40) { (it * Math.PI / 19.5).let { a -> Pt(200 + 80 * Math.cos(a), 200 + 80 * Math.sin(a)) } }
        assertEquals("Ellipse", kind(*circle)!!.kind)
        val corners = listOf(Pt(0.0, 0.0), Pt(200.0, 0.0), Pt(200.0, 100.0), Pt(0.0, 100.0), Pt(0.0, 0.0))
        val frame = corners.zipWithNext().flatMap { (a, b) -> List(20) { Pt(a.x + (b.x - a.x) * it / 20, a.y + (b.y - a.y) * it / 20) } }.toTypedArray()
        assertEquals(5, kind(*frame)!!.points.size)
        assertNull(kind(*Array(60) { Pt(it * 5.0, 40 * Math.sin(it / 3.0)) }))
    }
    @Test fun cardsFromAList() {
        val (cards, rest) = cardLines("Na; Natrium\nK\tKalium\nFe – Eisen\n\npH-Wert\nH2O - Wasser; flüssig\r\n")
        assertEquals(listOf("Na" to "Natrium", "K" to "Kalium", "Fe" to "Eisen", "H2O" to "Wasser; flüssig"), cards)
        assertEquals(listOf("pH-Wert"), rest)
        val grid = Item.make("Tabelle", Box(0.0, 0.0, 100.0, 50.0)) { put("value", "Zellkern | steuert | DNA\n | \nChloroplast | Fotosynthese") }
        assertEquals(listOf("Zellkern" to "steuert · DNA", "Chloroplast" to "Fotosynthese"), cardLines(cardText(listOf(grid))).first)
        val s = Core(app, Plain).store
        val b = s.addBook("Heft")
        s.addCards(b, cards)
        assertEquals(4, Store(app).cards(b).size)
    }
    @Test fun toolsStayAsTheyWere() {
        Core(app, Plain).desk.run { pen = pens[3]; pen.color = "DA291C"; pen.width = pen.sizes[2]; penOnly = true; shape = "Pfeil"; save() }
        Core(app, Plain).desk.run { assertEquals("Pinsel", pen.name); assertEquals("DA291C", pen.color); assertEquals(pen.sizes[2], pen.width, 0.0); assertTrue(penOnly); assertEquals("Pfeil", shape); assertEquals("000000", pens[0].color) }
    }
    @Test fun takesWhatOthersShare() {
        fun send(u: String) = incoming(app, android.content.Intent(android.content.Intent.ACTION_SEND).putExtra(android.content.Intent.EXTRA_STREAM, android.net.Uri.parse(u)))
        // Never its own files, whatever another app asks for.
        assertNull(send("file:///data/data/de.inkadium.app/databases/x"))
        assertNull(send("content://${app.packageName}.dateien/teilen/x.pdf"))
        assertEquals(1, send("content://com.beispiel/1")!!.files.size)
        val wrong = android.content.Intent(android.content.Intent.ACTION_SEND)
            .putExtra(android.content.Intent.EXTRA_STREAM, android.os.Bundle())
            .putExtra(android.content.Intent.EXTRA_TEXT, 42)
        assertNull(incoming(app, wrong))
        val uri = android.net.Uri.parse("content://com.beispiel/1")
        wrong.action = android.content.Intent.ACTION_SEND_MULTIPLE
        wrong.putParcelableArrayListExtra(android.content.Intent.EXTRA_STREAM, arrayListOf<android.os.Parcelable>(android.os.Bundle(), uri))
        assertEquals(listOf(uri), incoming(app, wrong)!!.files)
        val c = Core(app, Plain)
        val b = c.store.addBook("Sammlung")
        val n = c.store.tree(b).all().size
        val p = c.receive(app, Incoming(emptyList(), "Enzyme sind Biokatalysatoren"), b)
        assertEquals(n + 1, c.store.tree(b).all().size); assertEquals(p, c.store.tree(b).all().last())
        assertTrue(Store(app).page(p)!!.items.any { it.value.startsWith("Enzyme") })
        c.seen("a"); c.seen("b"); c.seen("a")
        assertEquals(listOf("a", "b"), Core(app, Plain).recent)
    }
    @Test fun foldedStaysFolded() {
        Core(app, Plain).run { fold("a"); fold("b"); fold("b") }
        assertEquals(setOf("a"), Core(app, Plain).folded.keys.toSet())
    }
    @Test fun cardsTemplatesVersions() {
        val s = Core(app, Plain).store
        val b = s.addBook("Heft")
        s.addCard(b, "Na", "Natrium")
        val (id, body) = s.cards(b).single()
        s.putCard(b, id, body.with { put("card", getJSONObject("card").with { put("known", true) }) })
        assertTrue(Store(app).cards(b).single().second.getJSONObject("card").getBoolean("known"))
        val p = s.tree(b).all().single()
        s.keep("Version", "Vorher", p)
        s.keep("Vorlage", "Protokoll", p)
        assertEquals(1, s.kept("Version", p).size); assertEquals(0, s.kept("Version", "x").size)
        val n = s.unpack(s.kept("Vorlage", null).single(), b, p)
        assertEquals(listOf(p, n), s.tree(b).all())
        assertEquals("Protokoll", s.title(n))
        s.putCard(b, id, null)
        assertTrue(s.cards(b).isEmpty())
    }
    @Test fun coursesWithServer() {
        assumeTrue(address != null)
        val admin = Other()
        admin.call("login", JSONObject().put("login", "admin").put("password", "nur-ein-test-1!"))
        val tag = System.nanoTime().toString().takeLast(8)
        fun person(role: String): Pair<Core, String> {
            val login = role.take(3) + tag
            val first = "erstes-Wort-77!"
            admin.call("createUser", JSONObject().put("login", login).put("name", "Test $role").put("role", role).put("password", first))
            val o = Other()
            o.call("login", JSONObject().put("login", login).put("password", first))
            o.call("password", JSONObject().put("current", first).put("password", first + "x"))
            // Every person has a device of their own.
            val own = object : android.content.ContextWrapper(app) {
                override fun getSharedPreferences(n: String, m: Int) = app.getSharedPreferences(n + login, m)
                override fun getFilesDir() = File(app.filesDir, login).apply { mkdirs() }
            }
            val api = Api(own, Plain)
            val id = api.signIn(address!!, login, first + "x")
            devices[role] = Courses(own, api)
            return Core(app, Plain) to id
        }
        person("teacher")
        val pupil = person("student").second
        val (t, s) = devices.getValue("teacher") to devices.getValue("student")
        assertTrue(t.staff); assertFalse(s.staff)
        // The class is made in the browser.
        val web = Other()
        web.call("login", JSONObject().put("login", "tea$tag").put("password", "erstes-Wort-77!x"))
        val course = web.call("createCourse", JSONObject().put("title", "Chemie $tag")).getString("id")
        web.call("member", JSONObject().put("course", course).put("users", array(listOf(pupil))).put("add", true))
        val painter = Painter { _, _ -> Picture.Missing }
        val sheet = Sheets.make("X", "Säuren").with(listOf(stroke(Pt(50.0, 50.0), Pt(300.0, 50.0)), Item.make("Rechteck", Box(10.0, 1500.0, 50.0, 50.0))))
        val node = t.handOut(course, sheet, painter)
        assertEquals(1, t.distribute(node, true, emptyList(), emptyList(), System.currentTimeMillis() / 1000 + 86400, false).getInt("count"))
        val task = s.course(course).getJSONArray("nodes").objects().first { it.text("area") == "student" && it.text("kind") == "page" }.getString("id")
        assertEquals(1, s.list().single().getInt("waiting"))

        // The pupil writes, saves, comes back to the same strokes and hands in.
        val pictures = HashMap<String, Bitmap>()
        val seeing = Painter { n, _ -> pictures[n]?.let { Picture.Ready(it) } ?: Picture.Missing }
        var w = s.open(task).work
        assertTrue(w.base.getJSONArray("pages").length() > 1)
        val below = s.below(w.base) { n, b -> pictures[n] = b }
        assertTrue(s.editable(w.base))
        val mine = listOf(stroke(Pt(100.0, 200.0), Pt(400.0, 220.0)))
        s.keep(task, Work(w.base, mine, w.answers, w.mark, true))
        assertTrue(s.unsent())
        w = s.send(w.base, below, mine, w.answers.map { "pH 3" }, seeing)
        assertFalse(s.unsent())
        s.open(task).let { o -> assertNull(o.other); assertEquals(1, o.work.items.size); assertEquals("pH 3", o.work.answers[0]); w = o.work }
        w = s.send(w.base, below, mine, w.answers, seeing, true)
        assertFalse(s.editable(s.open(task).work.base))

        // The teacher corrects in red and gives it back.
        var c = t.open(task).work
        assertTrue(t.editable(c.base)); assertEquals("pH 3", c.answers[0])
        val under = t.below(c.base) { n, b -> pictures[n] = b }
        val red = listOf(stroke(Pt(100.0, 300.0), Pt(200.0, 300.0)))
        c = t.send(c.base, under, red, c.answers, seeing)
        assertEquals(1, t.open(task).work.items.size)
        // A second change of the same correction.
        c = t.send(t.open(task).work.base, under, red + red.map { it.moved(0.0, 30.0) }, c.answers, seeing)
        t.review(c.base, "returned", "Bitte den pH-Wert begründen.")
        val back = s.open(task).work
        assertEquals("Bitte den pH-Wert begründen.", back.base.getString("feedback"))
        assertTrue(s.editable(back.base))
        assertTrue(s.below(back.base) { n, b -> pictures[n] = b }.any { it.asset.endsWith("-0-rot") })
        // Changed elsewhere meanwhile: unsent strokes are kept and offered.
        s.keep(task, Work(back.base, back.items + stroke(Pt(5.0, 5.0), Pt(50.0, 5.0)), back.answers, "0", true))
        assertNotNull(s.open(task).other)
        assertTrue(s.newPage(course, "Notiz").isNotEmpty())
    }
    private val devices = HashMap<String, Courses>()
    @Test fun syncWithServer() {
        assumeTrue(address != null)
        val core = Core(app, Plain)
        val notes = mutableListOf<String>()
        core.sync.note = { notes += it }
        assertThrows(ServerError::class.java) { core.api.signIn(address!!, "admin", "falsches-passwort") }
        core.api.signIn(address!!, "admin", "nur-ein-test-1!")
        val pad = Other().apply { call("login", JSONObject().put("login", "admin").put("password", "nur-ein-test-1!")) }

        // A notebook from here, with a picture.
        val b = core.store.addBook("Von Android")
        val p = core.store.tree(b).all().single()
        val asset = core.store.addFile(ByteArray(3_000_000) { (it * 7).toByte() }.inputStream(), "png")
        val live = core.store.open(p)!!
        core.store.commit(live) { it.edit { put("paper", "A4 Hoch"); put("sheets", 2) }.with(it.items + Item.make("Bild", Box(0.0, 100.0, 50.0, 50.0)) { put("asset", asset) }) }
        core.sync.share(b)
        core.sync.round()
        assertFalse(core.trouble, core.store.unsaved())
        val row = pad.rows(b)
        val sent = JSONObject(row.getValue(p).getString("body"))
        assertEquals(3, sent.getInt("v"))
        assertEquals(3, sent.getJSONObject("page").getJSONArray("items").length())
        assertEquals(asset, row.getValue(p).getJSONArray("files").getJSONObject(0).getString("name"))
        assertTrue(row.containsKey(core.store.orderID(b)))

        // Both change the same page: both strokes stay, also while it is open here.
        val here = stroke(Pt(1.0, 1.0), Pt(5.0, 5.0))
        val there = stroke(Pt(50.0, 50.0), Pt(60.0, 60.0)).edit { put("nurAmMac", 3) }
        pad.write(b, p) { Page(it).let { q -> q.with(q.items + there) }.json() }
        core.store.commit(live) { it.with(it.items + here) }
        core.sync.round(); idle()
        val ids = core.store.page(p)!!.items.map { it.id }
        assertTrue(here.id in ids && there.id in ids)
        assertSame(live, core.store.live)
        assertEquals(2, live.page.count)
        val merged = JSONObject(pad.rows(b).getValue(p).getString("body")).getJSONObject("page").getJSONArray("items").objects()
        assertEquals(ids.toSet(), merged.map { it.getString("id") }.toSet())
        assertEquals(3, merged.first { it.getString("id") == there.id }.getInt("nurAmMac"))
        assertTrue(notes.isEmpty())

        // Layers from the Mac: the own stroke of this moment lies below them, and everything arrives there again.
        val top = stroke(Pt(70.0, 70.0), Pt(90.0, 90.0)).edit { put("layer", "Oben") }
        val style = layers("Notizen", """{"name":"Oben","opacity":0.5,"blend":"Multiplizieren","neu":1}""")
        pad.write(b, p) { Page(it).let { q -> q.edit { put("layers", style) }.with(q.items + top) }.json() }
        core.store.commit(live) { it.with(it.items + stroke(Pt(3.0, 3.0), Pt(9.0, 9.0))) }
        core.sync.round(); idle()
        assertNull(live.page.readOnly)
        JSONObject(pad.rows(b).getValue(p).getString("body")).let {
            assertEquals(4, it.getInt("v"))
            assertTrue(same(style, it.getJSONObject("page").getJSONArray("layers")))
            assertEquals(ids.size + 2, it.getJSONObject("page").getJSONArray("items").length())
            assertEquals(top.id, it.getJSONObject("page").getJSONArray("items").objects().last().getString("id"))
        }
        assertTrue(notes.isEmpty())

        // The same object in both places: theirs counts, the own version becomes a copy.
        pad.write(b, p) { Page(it).let { q -> q.with(q.items.map { t -> if (t.id == here.id) t.moved(100.0, 0.0) else t }) }.json() }
        core.store.commit(live) { it.with(it.items.map { t -> if (t.id == here.id) t.moved(0.0, 100.0) else t }) }
        core.sync.round(); idle()
        assertEquals(1, notes.size)
        val pages = core.store.tree(b).all()
        assertEquals(2, pages.size)
        assertTrue(pages.any { core.store.title(it).endsWith("Stand vom Android-Gerät") })
        assertEquals(99.0, core.store.page(p)!!.items.first { it.id == here.id }.box.x, 0.5)
        assertFalse(core.store.unsaved())

        // Deleted there, changed here: it stays. Deleted there only: it goes.
        core.store.close()
        val copy = pages.first { it != p }
        pad.write(b, p) { null }
        core.store.rename(p, "Bleibt")
        core.sync.round()
        assertEquals("Bleibt", core.store.title(p))
        assertEquals("Bleibt", JSONObject(pad.rows(b).getValue(p).getString("body")).getJSONObject("page").getString("name"))
        pad.write(b, copy) { null }
        core.sync.round()
        assertEquals(listOf(p), core.store.tree(b).all())
        // Deleted here: gone there too, but in the archive of this device.
        core.store.remove(p)
        core.sync.round()
        assertTrue(pad.rows(b).getValue(p).isNull("body"))
        assertEquals(1, core.store.archive().size)
        core.store.restore(core.store.archive().single())
        core.sync.round()
        assertFalse(pad.rows(b).getValue(p).isNull("body"))

        // A second device gets everything, also the file. The first one signs out and leaves nothing.
        val hash = core.store.hash(asset)!!
        core.store.file(hash).delete()
        assertEquals(hash, core.store.sha(core.sync.load(hash)))
        val alone = core.store.addBook("Nur hier")
        core.sync.signOut()
        assertEquals(listOf(alone), core.store.library().map { it.id })
        assertFalse(core.store.file(hash).exists() && core.store.archive().isEmpty())
        assertThrows(ServerError::class.java) { core.api.call("books") }
        core.api.signIn(address, "admin", "nur-ein-test-1!")
        core.sync.round()
        assertTrue(core.store.library().any { it.id == b })
        assertEquals("Bleibt", core.store.title(p))
    }

    @Test fun drawPages() {
        val source = File(System.getenv("INKADIUM_PAGES") ?: return)
        for (f in source.listFiles { f -> f.name.endsWith(".json") }!!) {
            val p = Page(JSONObject(f.readText()))
            val b = Bitmap.createBitmap(1200, 1500, Bitmap.Config.ARGB_8888).apply { eraseColor(-1) }
            Painter { _, _ -> Picture.Missing }.page(Canvas(b).apply { scale(2f, 2f) }, p, Box(0.0, 0.0, 600.0, 750.0), 2.0)
            File(f.path.replace(".json", "-android.png")).outputStream().use { b.compress(Bitmap.CompressFormat.PNG, 100, it) }
        }
    }
}
