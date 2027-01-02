package de.inkadium.app

import android.app.Application
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.SystemClock
import android.view.InputDevice
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File
import kotlin.math.sin

/** Operates the screens like a person would. With INKADIUM_SHOTS it keeps pictures of them. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h860dp-420dpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class ScreenTest {
    @get:Rule val rule = createAndroidComposeRule<ComponentActivity>()
    private val core by lazy { Core(ApplicationProvider.getApplicationContext(), Plain) }

    private fun sheet(v: View = rule.activity.window.decorView): SheetView? = v as? SheetView ?: (v as? ViewGroup)?.let { g -> (0 until g.childCount).firstNotNullOfOrNull { sheet(g.getChildAt(it)) } }
    // Dialogs with a text field never come to rest in this test tool, also plain ones. They are tested on a device.
    private fun settle() { repeat(8) { rule.mainClock.advanceTimeBy(80); Thread.sleep(40); shadowOf(android.os.Looper.getMainLooper()).idle() } }
    private fun SemanticsNodeInteraction.tap() { performClick(); settle() }
    private fun shot(name: String) {
        settle()
        val dir = System.getenv("INKADIUM_SHOTS") ?: return
        val views = org.robolectric.shadows.ShadowView::class.java.let { android.view.inspector.WindowInspector.getGlobalWindowViews() }
        val b = Bitmap.createBitmap(rule.activity.window.decorView.width, rule.activity.window.decorView.height, Bitmap.Config.ARGB_8888)
        val c = Canvas(b)
        for (v in views) { if (v !== rule.activity.window.decorView) c.drawColor(0x55000000); c.save(); if (v.width < b.width) c.translate((b.width - v.width) / 2f, (b.height - v.height) / 2f); v.draw(c); c.restore() }
        File(dir, "$name.png").outputStream().use { b.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }
    private fun touch(type: Int, vararg p: Pair<Float, Float>) {
        val v = sheet()!!
        val t = SystemClock.uptimeMillis()
        rule.runOnUiThread {
            p.forEachIndexed { i, (x, y) ->
                val prop = MotionEvent.PointerProperties().apply { id = 0; toolType = type }
                val at = MotionEvent.PointerCoords().apply { this.x = x; this.y = y; pressure = 0.3f + 0.5f * i / p.size; size = 1f }
                val action = if (i == 0) MotionEvent.ACTION_DOWN else if (i == p.size - 1) MotionEvent.ACTION_UP else MotionEvent.ACTION_MOVE
                v.dispatchTouchEvent(MotionEvent.obtain(t, t + i * 8L, action, 1, arrayOf(prop), arrayOf(at), 0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0))
            }
        }
        settle()
    }
    private fun wave(y: Float, x: Float = 150f, w: Float = 700f) = Array(60) { x + w * it / 59 to y + 60 * sin(it / 5f) }
    private val items get() = core.store.live!!.page.items

    @Test fun writeAPage() {
        rule.mainClock.autoAdvance = false
        rule.setContent { Look { Root(core) } }
        shot("01-leer")
        rule.onNodeWithContentDescription("Neues Heft").assertExists()
        rule.runOnUiThread { core.go(Place.Pages(core.store.addBook("Biologie 9"))) }
        settle()
        assertEquals(Place.Pages(core.store.library().single().id), core.path.last())
        rule.onNodeWithContentDescription("Neue Seite").tap()
        settle()
        val id = (core.path.last() as Place.Sheet).page

        // A new page is there to be written on.
        assertEquals(Tool.Pen, core.desk.tool)
        rule.onNodeWithContentDescription("Ansehen").tap()
        // To look at: a finger moves the sheet and leaves no ink.
        touch(MotionEvent.TOOL_TYPE_FINGER, *wave(700f))
        assertEquals(2, items.size)
        rule.runOnUiThread { sheet()!!.fit() }
        rule.onNodeWithContentDescription("Stift").tap()
        touch(MotionEvent.TOOL_TYPE_FINGER, *wave(500f))
        assertEquals(3, items.size)
        assertNull(items.last().widths)
        rule.onNodeWithContentDescription("Textmarker").tap()
        touch(MotionEvent.TOOL_TYPE_FINGER, *wave(700f))
        assertEquals("Textmarker", items.last().kind)
        rule.onNodeWithContentDescription("Pinsel").tap()
        // A real pen: pressure counts, and from now on fingers only move.
        touch(MotionEvent.TOOL_TYPE_STYLUS, *wave(900f))
        assertNotNull(items.last().widths)
        assertEquals(5, items.size)
        Thread.sleep(450); SystemClock.sleep(500)
        touch(MotionEvent.TOOL_TYPE_FINGER, *wave(1100f))
        assertEquals(5, items.size)
        rule.runOnUiThread { sheet()!!.fit() }
        shot("02-stift")
        // The back end of the pen rubs out.
        touch(MotionEvent.TOOL_TYPE_ERASER, 500f to 380f, 500f to 450f, 500f to 520f, 500f to 600f)
        assertEquals(6, items.size)
        rule.onNodeWithContentDescription("Rückgängig").tap()
        assertEquals(5, items.size)
        rule.onNodeWithContentDescription("Wiederholen").tap()
        assertEquals(6, items.size)

        rule.onNodeWithContentDescription("Formen").tap()
        rule.onNodeWithText("Ellipse").tap()
        SystemClock.sleep(500)
        touch(MotionEvent.TOOL_TYPE_FINGER, 200f to 1150f, 400f to 1250f, 600f to 1350f)
        assertEquals("Ellipse", items.last().kind)
        shot("03-formen")
        rule.onNodeWithContentDescription("Auswahl").tap()
        val before = items.last()
        val z = 700.0
        assertTrue(z > 0)
        // Choose and move the ellipse by its line.
        SystemClock.sleep(500)
        touch(MotionEvent.TOOL_TYPE_FINGER, 200f to 1250f, 200f to 1250f)
        shot("04-auswahl")
        rule.onNodeWithContentDescription("Duplizieren").assertExists()
        touch(MotionEvent.TOOL_TYPE_FINGER, 400f to 1250f, 450f to 1290f, 500f to 1350f)
        val moved = items.first { it.id == before.id }
        assertTrue(moved.box.x > before.box.x + 20)
        rule.onNodeWithContentDescription("Strecken und spiegeln").tap()
        rule.onNodeWithText("Strecken oder stauchen").assertExists()
        rule.onNodeWithText("Waagerecht spiegeln").tap()
        assertEquals(-moved.sx, items.first { it.id == before.id }.sx, 1e-9)
        shot("05-strecken")
        rule.onNodeWithContentDescription("Löschen").tap()
        assertEquals(6, items.size)

        // In front of a class: nothing private, no tools.
        rule.onNodeWithContentDescription("Weitere Funktionen").tap()
        rule.onNodeWithText("Präsentationsmodus").tap()
        rule.onNodeWithContentDescription("Laserpointer").tap()
        touch(MotionEvent.TOOL_TYPE_FINGER, *wave(800f))
        assertEquals(6, items.size)
        shot("07-praesentation")
        rule.onNodeWithContentDescription("Präsentation beenden").tap()

        rule.onNodeWithContentDescription("Einfügen").tap()
        shot("06-einfuegen")
        rule.onNodeWithText("Tabelle").tap()
        assertEquals("Tabelle", items.last().kind)
        shot("08-seite")
        rule.onNodeWithContentDescription("Weitere Funktionen").tap()
        shot("09-menue")
        rule.onNodeWithText("Papier und Raster").tap()
        rule.onNodeWithText("A4 Hoch").tap()
        // Strokes reach beyond the upright sheet: nothing changes, the dialog says why.
        rule.onNodeWithText("Nicht gewechselt", substring = true).assertExists()
        assertEquals("Endlos", core.store.live!!.page.paper)
        rule.onNodeWithText("A4 Quer").tap()
        rule.onNodeWithText("Karos").tap()
        rule.onNodeWithText("Fertig").tap()
        shot("10-a4")
        assertEquals("A4 Quer", core.store.live!!.page.paper)

        // The next page has the same pen in hand and takes what was copied.
        rule.onNodeWithContentDescription("Ansehen").tap()
        rule.runOnUiThread { sheet()!!.let { core.desk.clip = items.filter { t -> t.kind == "Ellipse" || t.kind == "Tabelle" } } }
        rule.onNodeWithContentDescription("Neue Seite dahinter").tap()
        settle()
        assertEquals(Tool.Pen, core.desk.tool); assertEquals("Pinsel", core.desk.pen.name)
        val copied = items.size
        rule.onNodeWithContentDescription("Einfügen").tap()
        rule.onNodeWithText("Aus Zwischenablage").tap()
        assertEquals(copied + core.desk.clip.size, items.size)
        shot("14-kopiert")
        rule.onNodeWithContentDescription("Stift").tap()
        rule.onNodeWithContentDescription("Vorige Seite").tap()
        settle()
        assertEquals(Place.Sheet(id), core.path.last()); assertEquals(Tool.Pen, core.desk.tool)
        rule.onNodeWithContentDescription("Zurück").tap()
        shot("11-seiten")
        rule.onNodeWithContentDescription("Zurück").tap()
        shot("12-hefte")
        // Everything survived closing.
        assertEquals(7, Store(ApplicationProvider.getApplicationContext()).page(id)!!.items.size)
        rule.onNodeWithContentDescription("Konto · nicht angemeldet").tap()
        shot("13-konto")
        rule.onNodeWithText("Server").assertExists()
    }
}
