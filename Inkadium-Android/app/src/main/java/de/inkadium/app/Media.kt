package de.inkadium.app

import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.graphics.pdf.PdfRenderer
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.util.LruCache
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.max

/** Pictures and PDF pages of the objects. An answer comes at once, "ready" tells when there is more. */
class Media(private val store: Store, private val sync: Sync) {
    private val worker = Executors.newFixedThreadPool(2)
    private val main = Handler(Looper.getMainLooper())
    private val known = object : LruCache<String, Bitmap>(160 * 1024 * 1024) { override fun sizeOf(k: String, v: Bitmap) = v.byteCount }
    private val busy = HashSet<String>()
    private val failed = HashMap<String, Long>()
    private val broken = HashSet<String>()
    val listeners = mutableSetOf<() -> Unit>()
    /** Pictures of an open course page. They never become files of a notebook. */
    val pinned = java.util.concurrent.ConcurrentHashMap<String, Bitmap>()

    fun get(name: String, index: Int): Picture {
        pinned[name]?.let { return Picture.Ready(it) }
        if (name.isEmpty()) return Picture.Missing
        val hash = store.hash(name) ?: return Picture.Missing
        val pdf = name.endsWith(".pdf", true)
        val key = if (pdf) "$hash#$index" else hash
        known.get(key)?.let { return Picture.Ready(it) }
        synchronized(busy) {
            if (key in broken) return Picture.Missing
            // Offline: another attempt after a while.
            if ((failed[key] ?: 0) > System.currentTimeMillis() - 15000 || !busy.add(key)) return Picture.Later
        }
        worker.execute {
            val r = runCatching { sync.load(hash) }.mapCatching { f -> runCatching { if (pdf) page(f, index) else image(f) }.onFailure { synchronized(busy) { broken += key } }.getOrThrow() }
            synchronized(busy) { busy -= key; if (r.isFailure) failed[key] = System.currentTimeMillis() }
            r.getOrNull()?.let { known.put(key, it) }
            main.post { listeners.toList().forEach { it() } }
        }
        return Picture.Later
    }
    /** For output: waits until the picture is there. */
    fun now(name: String, index: Int): Picture {
        pinned[name]?.let { return Picture.Ready(it) }
        val hash = store.hash(name) ?: return Picture.Missing
        val pdf = name.endsWith(".pdf", true)
        val key = if (pdf) "$hash#$index" else hash
        return Picture.Ready(known.get(key) ?: runCatching { sync.load(hash).let { if (pdf) page(it, index) else image(it) } }.getOrNull()?.also { known.put(key, it) } ?: return Picture.Missing)
    }

    companion object {
        const val SIDE = 2400
        fun image(f: File): Bitmap = ImageDecoder.decodeBitmap(ImageDecoder.createSource(f)) { d, info, _ ->
            // The sheet and small pictures are drawn without the graphics chip.
            d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            val k = max(info.size.width, info.size.height) / SIDE.toDouble()
            if (k > 1) d.setTargetSize((info.size.width / k).toInt().coerceAtLeast(1), (info.size.height / k).toInt().coerceAtLeast(1))
        }
        // The reader of Android takes one file at a time.
        @Synchronized fun <T> pdf(f: File, use: (PdfRenderer) -> T): T = ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY).use { d -> PdfRenderer(d).use(use) }
        fun page(f: File, index: Int): Bitmap = pdf(f) { r ->
            r.openPage((index - 1).coerceIn(0, r.pageCount - 1)).use { p ->
                val k = SIDE / max(p.width, p.height).toDouble()
                Bitmap.createBitmap((p.width * k).toInt().coerceAtLeast(1), (p.height * k).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888).also { it.eraseColor(-1); p.render(it, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY) }
            }
        }
    }
}
