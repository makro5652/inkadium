package de.inkadium.app

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.os.SystemClock
import android.view.GestureDetector
import android.view.MotionEvent
import android.view.View
import android.widget.OverScroller
import androidx.core.graphics.createBitmap
import java.util.concurrent.Executors
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * The sheet on the screen. A picture of the page is drawn on a thread of its own, whatever moves lies above it.
 * So the pen never waits for a full page.
 */
@SuppressLint("ViewConstructor")
class SheetView(context: Context, private val editor: Editor, private val media: Media, private val views: MutableMap<String, View3>) : View(context) {
    data class View3(val x: Double, val y: Double, val z: Double)
    /** Opens a text, table, link or file. */
    var open: (Item, Pt) -> Unit = { _, _ -> }
    var newText: (Pt) -> Unit = {}
    var zoomed: (Double) -> Unit = {}
    /** Others are watching: private objects stay away and texts do not open. */
    var guest = false
        set(v) { if (field != v) { field = v; draw() } }
    /** The finger points instead of drawing. */
    var laser = false

    private val density = resources.displayMetrics.density.toDouble()
    private var at = View3(0.0, 0.0, 1.0)
        set(v) { field = v; views[editor.live.id] = v; zoomed(v.z / density) }
    private var placed = false
    private val above = Painter(media::get)
    private val arrived = { draw() }
    private val rim = Paint().apply { color = 0x33000000; style = Paint.Style.STROKE; strokeWidth = 1f }
    private val mark = Paint(Paint.ANTI_ALIAS_FLAG)

    // MARK: The picture below

    private class Shot(val bitmap: Bitmap, val at: View3, val page: Page, val skip: Set<String>)
    private val worker = Executors.newSingleThreadExecutor()
    private val below = Painter(media::get)
    private var shot: Shot? = null
    private var spare: Bitmap? = null
    private var busy = false
    private var again = false
    /** What an unfinished action shows instead of the page, and what it leaves out. */
    private var preview: Page? = null
    private var skip: Set<String> = emptySet()
    /** Tape that is open right now. Only this view knows it: never saved or exported, closed again on another page. */
    var peeled = emptySet<String>()
        private set
    /** Closed tape hides and protects what lies below it. */
    private fun covered(p: Pt) = editor.page.items.any { it.tape && it.id !in peeled && editor.page.shows(it) && it.touches(p, 0.0) }
    /** The tape a tap at this place opens or closes. Open tape leaves links and files below to answer, except on its frame. */
    private fun tape(p: Pt): Item? {
        val here = editor.page.items.filter { it.tape && editor.page.shows(it) && !(guest && it.hidden) && it.touches(p, 0.0) }
        here.lastOrNull { it.id !in peeled }?.let { return it }
        val below = editor.page.hit(p, 0.0) { it.kind in answers && !(guest && it.hidden) } != null
        return here.lastOrNull { !below || it.onFrame(p, 8 / (at.z / density)) }
    }
    private val answers get() = setOf("Link", "Audio", "Datei")
    private var tapeTook = false
    /** A tap opens or closes the tape at this place. */
    fun tap(p: Pt): Boolean {
        val t = tape(p) ?: return false
        peeled = if (t.id in peeled) peeled - t.id else peeled + t.id
        tapeTook = true
        draw()
        return true
    }

    private fun shown(p: Page) = if (!guest) p else p.with(p.items.filter { !it.hidden && it.kind != "Druckrahmen" })
    private fun draw() {
        invalidate()
        if (width == 0 || height == 0 || !isAttachedToWindow) return
        if (busy) { again = true; return }
        busy = true
        val page = shown(preview ?: editor.page)
        val v = at
        val left = skip
        val open = peeled
        val b = spare?.takeIf { it.width == width && it.height == height } ?: createBitmap(width, height)
        spare = null
        worker.execute {
            val c = Canvas(b)
            b.eraseColor(0)
            c.translate(v.x.toFloat(), v.y.toFloat())
            c.scale(v.z.toFloat(), v.z.toFloat())
            below.page(c, page, Box(-v.x / v.z, -v.y / v.z, b.width / v.z, b.height / v.z), v.z / density, left, peeled = open)
            post {
                spare = shot?.bitmap
                shot = Shot(b, v, page, left)
                busy = false
                invalidate()
                if (again) { again = false; draw() }
            }
        }
    }
    override fun onDraw(c: Canvas) {
        c.drawColor(if (dark) 0xFF1E2128.toInt() else 0xFFE6EFF1.toInt())
        val page = editor.page
        page.size?.let { s ->
            // Paper at once, also where the picture is not ready yet.
            val r = Box(at.x, at.y, s.x * at.z, s.y * at.z).f()
            mark.style = Paint.Style.FILL
            mark.color = page.tint?.let(::rgb) ?: -1
            c.drawRect(r, mark)
            c.drawRect(r, rim)
        } ?: c.drawColor(page.tint?.let(::rgb) ?: -1)
        shot?.let { s ->
            val k = (at.z / s.at.z).toFloat()
            c.drawBitmap(s.bitmap, Matrix().apply { setScale(k, k); postTranslate((at.x - s.at.x * k).toFloat(), (at.y - s.at.y * k).toFloat()) }, if (k == 1f) null else smooth)
        }
        c.save()
        c.translate(at.x.toFloat(), at.y.toFloat())
        c.scale(at.z.toFloat(), at.z.toFloat())
        page.size?.let { c.clipRect(0f, 0f, it.x.toFloat(), it.y.toFloat()) }
        // What was added since the picture was drawn.
        shot?.let { s ->
            val (old, now) = s.page.items to shown(preview ?: page).items
            if (now !== old && now.size > old.size) {
                var n = 0
                val fresh = now.filter { t -> if (n < old.size && t === old[n]) { n++; false } else true }
                if (n == old.size) for (t in fresh) if (t.id !in skip) lifted(c, page, t)
            }
        }
        act?.items()?.forEach { lifted(c, page, it) }
        if (page.count > 1) {
            val unit = (density / at.z).toFloat()
            mark.style = Paint.Style.FILL
            mark.color = 0xFF657889.toInt()
            mark.textSize = 11 * unit
            mark.strokeWidth = unit
            val step = page.sheet!!.y * at.z
            val first = max(1, ((-at.y - 20 * density) / step).toInt())
            val last = min(page.count - 1, ((height - at.y) / step).toInt())
            for (i in first..last) {
                val r = page.rect(i)
                c.drawLine(0f, r.y.toFloat(), r.w.toFloat(), r.y.toFloat(), mark)
                c.drawText("Blatt ${i + 1}", 6 * unit, r.y.toFloat() + 14 * unit, mark)
            }
        }
        c.restore()
        c.save()
        c.translate(at.x.toFloat(), at.y.toFloat())
        c.scale(at.z.toFloat(), at.z.toFloat())
        act?.paint(c)
        if (act?.moves != true) editor.chosen.takeIf { it.isNotEmpty() }?.let { frame(c, Frame(it, at.z / density)) }
        c.restore()
    }
    // shortcut: an object in motion shows the opacity of its layer, but no blend mode or mask until the picture is drawn again.
    private fun lifted(c: Canvas, page: Page, t: Item) {
        val n = c.save()
        page.opacity(t.layer).let { if (it < 1) c.saveLayerAlpha(null, (255 * it).toInt()) }
        above.item(c, t)
        c.restoreToCount(n)
    }
    private val smooth = Paint(Paint.FILTER_BITMAP_FLAG)
    private val dark get() = resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK == android.content.res.Configuration.UI_MODE_NIGHT_YES
    private fun frame(c: Canvas, f: Frame) {
        val z = at.z / density
        c.save()
        c.concat(f.turn.matrix())
        fun pen(style: Paint.Style, color: Int) = mark.apply { this.style = style; this.color = color; strokeWidth = (1.5 / z).toFloat() }
        val blue = 0xFF087FE8.toInt()
        c.drawRect(f.rect.f(), pen(Paint.Style.STROKE, blue))
        c.drawLine(f.knob.x.toFloat(), f.knob.y.toFloat(), f.knob.x.toFloat(), f.rect.y.toFloat(), mark)
        for (p in f.edges) {
            val s = 5 / z
            val r = Box(p.x - s, p.y - s, 2 * s, 2 * s).f()
            c.drawRect(r, pen(Paint.Style.FILL, -1))
            c.drawRect(r, pen(Paint.Style.STROKE, blue))
        }
        for (p in f.corners) {
            c.drawCircle(p.x.toFloat(), p.y.toFloat(), (6 / z).toFloat(), pen(Paint.Style.FILL, -1))
            c.drawCircle(p.x.toFloat(), p.y.toFloat(), (6 / z).toFloat(), pen(Paint.Style.STROKE, blue))
        }
        c.drawCircle(f.knob.x.toFloat(), f.knob.y.toFloat(), (9 / z).toFloat(), pen(Paint.Style.FILL, blue))
        c.restore()
    }

    override fun onAttachedToWindow() { super.onAttachedToWindow(); media.listeners += arrived; editor.changed = ::draw; draw() }
    override fun onDetachedFromWindow() { media.listeners -= arrived; editor.changed = {}; worker.shutdown(); super.onDetachedFromWindow() }
    override fun onSizeChanged(w: Int, h: Int, ow: Int, oh: Int) {
        if (!placed && w > 0) {
            placed = true
            views[editor.live.id]?.let { at = it } ?: fit()
        }
        draw()
    }

    // MARK: Moving the sheet

    fun fit() {
        roll.forceFinished(true)
        val a = editor.page.area
        val w = if (editor.page.size != null) a.w else min(a.w, 780.0)
        val room = 10 * density
        val z = ((width - 2 * room) / w).coerceIn(0.1 * density, 3 * density)
        at = View3(if (editor.page.size != null) (width - w * z) / 2 else room - a.x * z, 14 * density, z)
        draw()
    }
    private fun toPage(x: Float, y: Float) = Pt((x - at.x) / at.z, (y - at.y) / at.z)
    /** Where something new belongs: the middle of what is seen, on the paper. */
    fun spot(): Pt = toPage(width / 2f, height * 0.4f).let { p -> editor.page.size?.let { Pt(p.x.coerceIn(0.0, it.x), p.y.coerceIn(0.0, it.y)) } ?: p }
    private fun held(v: View3): View3 {
        val a = editor.page.size?.let { Box(0.0, 0.0, it.x, it.y) } ?: editor.page.area.grown(1200.0)
        // A part of the sheet always stays in sight.
        fun hold(p: Double, from: Double, to: Double, room: Int): Double {
            val (lo, hi) = -to * v.z to room - from * v.z
            val keep = min(room * 0.35, (to - from) * v.z * 0.5)
            return p.coerceIn(lo + keep, hi - keep)
        }
        return View3(hold(v.x, a.x, a.r, width), hold(v.y, a.y, a.b, height), v.z)
    }
    private fun pan(dx: Double, dy: Double) { at = held(View3(at.x + dx, at.y + dy, at.z)); draw() }
    private fun zoom(z: Double, x: Double, y: Double) {
        val n = z.coerceIn(0.1 * density, 12 * density)
        val k = n / at.z
        at = held(View3(x - (x - at.x) * k, y - (y - at.y) * k, n))
        draw()
    }
    private val roll = OverScroller(context)
    override fun computeScroll() {
        if (!roll.computeScrollOffset()) return
        at = held(View3(roll.currX.toDouble(), roll.currY.toDouble(), at.z))
        draw()
        if (!roll.isFinished) postInvalidateOnAnimation()
    }

    // MARK: Fingers and pen

    private abstract inner class Act(val id: Int) {
        open val moves = false
        open fun items(): List<Item> = emptyList()
        open fun paint(c: Canvas) = Unit
        abstract fun move(p: Pt, e: MotionEvent, h: Int, x: Float, y: Float)
        open fun end() = Unit
        open fun cancel() = Unit
    }
    private var act: Act? = null
    private var penAt = -1000L
    private var pinch: Triple<Double, Double, Double>? = null
    private val taps = GestureDetector(context, object : GestureDetector.SimpleOnGestureListener() {
        override fun onFling(a: MotionEvent?, b: MotionEvent, vx: Float, vy: Float): Boolean {
            if (act !is Panning) return false
            roll.fling(at.x.toInt(), at.y.toInt(), vx.toInt(), vy.toInt(), -10_000_000, 10_000_000, -10_000_000, 10_000_000)
            postInvalidateOnAnimation()
            return true
        }
        override fun onDoubleTap(e: MotionEvent): Boolean {
            if (editor.tool != Tool.Hand) return false
            val p = toPage(e.x, e.y)
            // Two quick taps on tape open and close it, the view stays.
            if (tapeTook || covered(p)) return true
            val t = editor.page.hit(p, 8 / (at.z / density)) { it.kind in opens && !(guest && (it.hidden || it.kind == "Text" || it.kind == "Tabelle")) }
            if (t != null) open(t, p) else fit()
            return true
        }
        override fun onSingleTapConfirmed(e: MotionEvent): Boolean {
            if (editor.tool != Tool.Hand) return false
            val p = toPage(e.x, e.y)
            // What lies below tape is not opened, and the tap belonged to the tape.
            if (tapeTook || covered(p)) return true
            // Links and sounds answer to one tap, also below other objects.
            editor.page.hit(p, 0.0) { it.kind in answers && !(guest && it.hidden) }?.let { open(it, p) }
            return true
        }
    })
    private val opens = setOf("Text", "Tabelle", "Link", "Audio", "Datei")

    private fun spread(e: MotionEvent): Triple<Double, Double, Double> {
        val (x, y) = (e.getX(1) - e.getX(0)).toDouble() to (e.getY(1) - e.getY(0)).toDouble()
        return Triple(max(10.0, hypot(x, y)), e.getX(0) + x / 2, e.getY(0) + y / 2)
    }
    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        val i = e.actionIndex
        val type = e.getToolType(i)
        val pen = type == MotionEvent.TOOL_TYPE_STYLUS || type == MotionEvent.TOOL_TYPE_ERASER
        if (pen) penAt = SystemClock.uptimeMillis()
        if (!pen) taps.onTouchEvent(e)
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                roll.forceFinished(true)
                if (pen) {
                    if (type == MotionEvent.TOOL_TYPE_STYLUS && !editor.penOnly && editor.tool != Tool.Hand) editor.penOnly = true
                    // The palm came first.
                    act?.cancel()
                    act = null
                    pinch = null
                    requestUnbufferedDispatch(e)
                } else {
                    if (act != null && act !is Panning && e.getToolType(max(0, e.findPointerIndex(act!!.id))) != MotionEvent.TOOL_TYPE_FINGER || SystemClock.uptimeMillis() - penAt < 400) return true
                    if (e.pointerCount == 2) {
                        act?.cancel()
                        act = null
                        settle()
                        pinch = spread(e)
                        return true
                    }
                    if (e.pointerCount > 2 || pinch != null) return true
                }
                begin(e, i, pen, type == MotionEvent.TOOL_TYPE_ERASER || pen && e.buttonState and (MotionEvent.BUTTON_STYLUS_PRIMARY or MotionEvent.BUTTON_SECONDARY) != 0)
            }
            MotionEvent.ACTION_MOVE -> {
                val old = pinch
                if (old != null) {
                    if (e.pointerCount < 2) return true
                    val now = spread(e)
                    at = View3(at.x + now.second - old.second, at.y + now.third - old.third, at.z)
                    zoom(at.z * now.first / old.first, now.second, now.third)
                    pinch = now
                    return true
                }
                val a = act ?: return true
                val n = e.findPointerIndex(a.id)
                if (n < 0) return true
                for (h in 0 until e.historySize) a.move(toPage(e.getHistoricalX(n, h), e.getHistoricalY(n, h)), e, h, e.getHistoricalX(n, h), e.getHistoricalY(n, h))
                a.move(toPage(e.getX(n), e.getY(n)), e, -1, e.getX(n), e.getY(n))
                invalidate()
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> {
                if (pinch != null) {
                    // The finger that stays does not start to draw.
                    if (e.pointerCount <= 1) { pinch = null; draw() }
                    return true
                }
                val a = act ?: return true
                if (a.id != e.getPointerId(i)) return true
                act = null
                a.end()
                settle()
            }
            MotionEvent.ACTION_CANCEL -> { act?.cancel(); act = null; pinch = null; settle() }
        }
        return true
    }
    private fun settle() {
        preview = null
        skip = emptySet()
        draw()
    }
    private fun begin(e: MotionEvent, i: Int, pen: Boolean, rub: Boolean) {
        val id = e.getPointerId(i)
        val p = toPage(e.getX(i), e.getY(i))
        val tool = editor.tool
        tapeTook = false
        act = if (laser) Pointing(id, p) else if (tool == Tool.Hand && !rub || !pen && editor.penOnly && tool in setOf(Tool.Pen, Tool.Eraser)) Panning(id, e.getX(i), e.getY(i))
        else if (editor.page.readOnly != null) Panning(id, e.getX(i), e.getY(i))
        else if (rub) Rubbing(id, p)
        else if (tool in setOf(Tool.Pen, Tool.Shape) && editor.blocked != null) { editor.refuse(); Panning(id, e.getX(i), e.getY(i)) }
        else when (tool) {
            Tool.Pen -> Drawing(id, p, if (pen) e.getPressure(i) else null)
            Tool.Eraser -> Rubbing(id, p)
            Tool.Shape -> Shaping(id, p)
            Tool.Select -> choose(id, p, e.getX(i), e.getY(i))
            else -> Tapping(id, p, e.getX(i), e.getY(i))
        }
        invalidate()
    }
    private inner class Panning(id: Int, private var x: Float, private var y: Float) : Act(id) {
        private val from = x to y
        private var far = false
        override fun move(p: Pt, e: MotionEvent, h: Int, x: Float, y: Float) {
            if (hypot(x - from.first, y - from.second) > 12 * density) far = true
            pan((x - this.x).toDouble(), (y - this.y).toDouble()); this.x = x; this.y = y
        }
        override fun end() { if (!far) tap(toPage(from.first, from.second)) }
    }
    private inner class Pointing(id: Int, var p: Pt) : Act(id) {
        override fun move(p: Pt, e: MotionEvent, h: Int, x: Float, y: Float) { this.p = p }
        override fun paint(c: Canvas) {
            val z = at.z / density
            c.drawCircle(p.x.toFloat(), p.y.toFloat(), (14 / z).toFloat(), mark.apply { style = Paint.Style.FILL; color = 0x55FF2020 })
            c.drawCircle(p.x.toFloat(), p.y.toFloat(), (6 / z).toFloat(), mark.apply { color = 0xFFFF2020.toInt() })
        }
    }
    private inner class Tapping(id: Int, val p: Pt, val x: Float, val y: Float) : Act(id) {
        var far = false
        override fun move(p: Pt, e: MotionEvent, h: Int, x: Float, y: Float) { if (hypot(x - this.x, y - this.y) > 12 * density) far = true; if (far) pan(0.0, 0.0) }
        override fun end() {
            if (far) return
            val t = editor.page.hit(p, 6 / (at.z / density)) { it.isText && !editor.page.fixed(it) }
            if (t != null) open(t, p) else newText(p)
        }
    }
    private inner class Drawing(id: Int, start: Pt, force: Float?) : Act(id) {
        val pen = editor.pen
        val pressed = force != null && pen.pressure
        val points = mutableListOf(start)
        val widths = mutableListOf(width(force ?: 1f))
        val ink = pen.ink()
        private var made: Item? = null
        /** A clean shape once the pen rests at the end of a stroke. It then follows the pen. */
        private var shape: Item? = null
        private var held = start
        private var calm = start
        private var now = start
        private val rest = Runnable {
            if (act !== this || shape != null) return@Runnable
            shape = Shapes.found(item())
            held = now
            if (shape != null) { performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS); invalidate() }
        }
        private fun wait(on: Boolean) { removeCallbacks(rest); if (on && pen.kind == "Stift") postDelayed(rest, 600) }
        fun width(f: Float) = (f * 1.5 + 0.15).coerceIn(0.2, 1.65)
        fun item() = made ?: run {
            val one = points.size == 1
            Item.path(pen.kind, if (one) listOf(points[0], Pt(points[0].x + 0.01, points[0].y)) else points, ink, if (!pressed) null else if (one) listOf(widths[0], widths[0]) else widths).also { made = it }
        }
        override fun items() = listOf(shape?.let { if (dist(held, now) * at.z / density < 8) it else Shapes.stretched(it, held, now) } ?: item())
        override fun cancel() = wait(false)
        override fun move(p: Pt, e: MotionEvent, h: Int, x: Float, y: Float) {
            now = p
            if (shape != null) return
            if (dist(p, calm) * at.z / density > 4) { calm = p; wait(true) }
            if (dist(p, points.last()) * at.z / density < 0.7) return
            points += p
            val n = e.findPointerIndex(id)
            widths += width(if (h < 0) e.getPressure(n) else e.getHistoricalPressure(n, h))
            made = null
        }
        override fun end() { wait(false); editor.add(items()) }
    }
    private inner class Shaping(id: Int, val a: Pt) : Act(id) {
        var b = a
        val ink = editor.pens.first { it.name == "Kugelschreiber" }.let { it.ink().put("enabled", false).put("width", max(1.4, editor.pen.width * if (editor.pen.kind == "Textmarker") 0.5 else 1.0)).put("color", if (editor.pen.kind == "Textmarker") "000000" else editor.pen.color) }
        override fun move(p: Pt, e: MotionEvent, h: Int, x: Float, y: Float) { b = p }
        private fun regular(n: Int): Item {
            val r = max(4.0, dist(a, b))
            val base = if (n == 6) 0.0 else -PI / 2
            val turn = Math.round((atan2(b.y - a.y, b.x - a.x) - base) / (PI / 12)) * (PI / 12) + base
            return Item.path("Linie", List(n + 1) { (turn + 2 * PI * (it % n) / n).let { w -> Pt(a.x + cos(w) * r, a.y + sin(w) * r) } }, ink)
        }
        override fun items(): List<Item> {
            if (dist(a, b) * at.z / density < 6) return emptyList()
            return listOf(when (editor.shape) {
                "Linie", "Pfeil" -> {
                    // Nearly level or upright lines become exactly that.
                    val w = atan2(b.y - a.y, b.x - a.x)
                    val near = Math.round(w / (PI / 4)) * (PI / 4)
                    val d = dist(a, b)
                    Item.path(editor.shape, listOf(a, if (abs(w - near) < 0.05) Pt(a.x + cos(near) * d, a.y + sin(near) * d) else b), ink)
                }
                "Dreieck" -> regular(3)
                "Sechseck" -> regular(6)
                else -> Item.make(editor.shape, Box.of(a, b), ink)
            })
        }
        override fun end() { items().takeIf { it.isNotEmpty() }?.let { editor.add(it) } }
    }
    private inner class Rubbing(id: Int, start: Pt) : Act(id) {
        var last = start
        var page = editor.page
        val before = page
        val screen = 11.0
        init { rub(start) }
        fun rub(p: Pt) {
            if (covered(p)) return
            val r = screen / (at.z / density)
            var hit = false
            val next = page.items.flatMap { t ->
                if (t.tape || page.fixed(t) || !page.shows(t) || t.kind !in lineKinds || !t.bounds.grown(r).has(p) || !t.touches(p, r)) listOf(t)
                else { hit = true; if (editor.wholeStrokes) emptyList() else fragments(t, p, r) }
            }
            if (hit) { page = page.with(next); preview = page; draw() }
        }
        override fun move(p: Pt, e: MotionEvent, h: Int, x: Float, y: Float) {
            val n = ceil(dist(last, p) * at.z / density / 6).toInt().coerceIn(1, 60)
            val from = last
            for (i in 1..n) rub(Pt(from.x + (p.x - from.x) * i / n, from.y + (p.y - from.y) * i / n))
            last = p
        }
        override fun paint(c: Canvas) { c.drawCircle(last.x.toFloat(), last.y.toFloat(), (screen / (at.z / density)).toFloat(), mark.apply { style = Paint.Style.STROKE; color = 0x99000000.toInt(); strokeWidth = (1.2 * density / at.z).toFloat() }) }
        override fun end() {
            if (page === before) return
            val after = page.items
            // Only what was rubbed changes, whatever arrived from another device meanwhile stays.
            val gone = before.items.map { it.id }.toSet() - after.map { it.id }.toSet()
            val fresh = after.filter { t -> before.items.none { it.id == t.id } }
            editor.edit { p -> if (p === before) p.with(after) else p.with(p.items.filter { it.id !in gone } + fresh) }
        }
    }
    private var tapped: Pair<String, Long>? = null
    private fun choose(id: Int, p: Pt, x: Float, y: Float): Act {
        val z = at.z / density
        val over = editor.page.hit(p, 12 / z) { !editor.page.fixed(it) && !(it.tape && it.id in peeled && !it.onFrame(p, 12 / z)) }
        var hold = editor.chosen.takeIf { it.isNotEmpty() }?.let { Frame(it, z).grip(p, z) }
        if (hold == null || hold.grip == Frame.Grip.Move && over != null && over.id !in editor.selection) {
            if (over == null) return Framing(id, p)
            editor.selection = editor.grouped(over)
            hold = Frame.Hold(Frame.Grip.Move)
        }
        return Moving(id, p, hold, x, y)
    }
    private inner class Moving(id: Int, val a: Pt, val hold: Frame.Hold, val x: Float, val y: Float) : Act(id) {
        val from = editor.chosen
        val frame = Frame(from, at.z / density)
        var now = from
        var far = false
        override val moves get() = far
        override fun items() = if (far) now else emptyList()
        override fun move(p: Pt, e: MotionEvent, h: Int, x: Float, y: Float) {
            if (!far) {
                if (hypot(x - this.x, y - this.y) < 7 * density) return
                far = true
                skip = editor.selection
                draw()
            }
            if (h < 0) now = from.map { frame.target(it, hold, a, p) }
        }
        override fun paint(c: Canvas) { if (far) frame(c, Frame(now, at.z / density)) }
        override fun end() {
            if (far) { val map = now.associateBy { it.id }; editor.items { l -> l.map { map[it.id] ?: it } }; return }
            val t = from.singleOrNull() ?: return
            val last = tapped
            tapped = t.id to SystemClock.uptimeMillis()
            // A second tap opens, a tap on a title too.
            val twice = last?.first == t.id && SystemClock.uptimeMillis() - last.second < 450
            if (t.tape) { if (twice) { tapped = null; tap(a) }; editor.refresh() }
            else if (twice || t.role == "title") { tapped = null; open(t, a) } else editor.refresh()
        }
    }
    private inner class Framing(id: Int, val a: Pt) : Act(id) {
        var b = a
        override fun move(p: Pt, e: MotionEvent, h: Int, x: Float, y: Float) { b = p }
        override fun paint(c: Canvas) {
            c.drawRect(Box.of(a, b).f(), mark.apply { style = Paint.Style.FILL; color = 0x1A087FE8 })
            c.drawRect(Box.of(a, b).f(), mark.apply { style = Paint.Style.STROKE; color = 0xFF087FE8.toInt(); strokeWidth = (density / at.z).toFloat() })
        }
        override fun end() {
            val r = Box.of(a, b)
            editor.selection = if (max(r.w, r.h) * at.z / density < 4) emptySet() else editor.page.items.filter { !editor.page.fixed(it) && editor.page.shows(it) && it.bounds.touches(r) }.flatMap(editor::grouped).toSet()
            editor.refresh()
        }
    }
}
