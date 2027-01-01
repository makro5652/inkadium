package de.inkadium.app

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.pdf.PdfDocument
import android.net.Uri
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import androidx.core.graphics.createBitmap
import java.io.File
import kotlin.math.ceil
import kotlin.math.min

/** Files that leave the app or come in. */
class Output(private val context: Context, private val store: Store, private val media: Media) {
    private fun place(name: String, ending: String): File {
        val dir = File(context.cacheDir, "teilen").apply { deleteRecursively(); mkdirs() }
        return File(dir, name.replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), "-").trim().take(80).ifEmpty { "Inkadium" } + "." + ending)
    }
    fun pdf(pages: List<String>, name: String): File {
        val doc = PdfDocument()
        val painter = Painter(media::now)
        try {
            var number = 0
            for (id in pages) {
                val p = store.page(id) ?: continue
                for (i in 0 until p.count) {
                    val a = p.rect(i)
                    val sheet = doc.startPage(PdfDocument.PageInfo.Builder(ceil(a.w).toInt(), ceil(a.h).toInt(), ++number).create())
                    sheet.canvas.translate((-a.x).toFloat(), (-a.y).toFloat())
                    painter.page(sheet.canvas, p, a, 1.0, plain = true)
                    doc.finishPage(sheet)
                }
            }
            return place(name, "pdf").also { f -> f.outputStream().use(doc::writeTo) }
        } finally {
            doc.close()
        }
    }
    fun png(id: String, name: String): File {
        val p = store.page(id)!!
        val a = p.area
        val k = min(2.5, 6000 / maxOf(a.w, a.h))
        val b = createBitmap(ceil(a.w * k).toInt(), ceil(a.h * k).toInt())
        val c = Canvas(b).apply { scale(k.toFloat(), k.toFloat()); translate((-a.x).toFloat(), (-a.y).toFloat()) }
        Painter(media::now).page(c, p, a, k, plain = true)
        return place(name, "png").also { f -> f.outputStream().use { b.compress(Bitmap.CompressFormat.PNG, 100, it) } }
    }
    /** A file of a page under its own name, for another app. */
    fun copy(file: File, name: String) = place(name.substringBeforeLast('.', name), name.substringAfterLast('.', "bin")).also { file.copyTo(it, true) }
    private fun type(f: File) = MimeTypeMap.getSingleton().getMimeTypeFromExtension(f.extension.lowercase()) ?: "application/octet-stream"
    private fun address(f: File) = FileProvider.getUriForFile(context, context.packageName + ".dateien", f)
    fun share(f: File) = Intent.createChooser(Intent(Intent.ACTION_SEND).setType(type(f)).putExtra(Intent.EXTRA_STREAM, address(f)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION).also { it.clipData = android.content.ClipData.newRawUri("", address(f)) }, null)
    fun view(f: File) = Intent.createChooser(Intent(Intent.ACTION_VIEW).setDataAndType(address(f), type(f)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), null)
    /** Where the camera puts a photo. */
    fun camera(fresh: Boolean): Pair<File, Uri> = File(File(context.cacheDir, "kamera").apply { mkdirs() }, "foto.jpg").let { if (fresh) it.delete(); it to address(it) }

    fun name(uri: Uri): String = runCatching { context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null } }.getOrNull() ?: uri.lastPathSegment ?: "Datei"
    /** A picture in a size that suits a page. JPEG for photos, PNG where something is transparent. */
    fun image(uri: Uri): Triple<String, Int, Int> {
        val b = android.graphics.ImageDecoder.decodeBitmap(android.graphics.ImageDecoder.createSource(context.contentResolver, uri)) { d, info, _ ->
            d.allocator = android.graphics.ImageDecoder.ALLOCATOR_SOFTWARE
            val k = maxOf(info.size.width, info.size.height) / 2400.0
            if (k > 1) d.setTargetSize((info.size.width / k).toInt().coerceAtLeast(1), (info.size.height / k).toInt().coerceAtLeast(1))
        }
        val clear = b.hasAlpha()
        val part = File.createTempFile("bild", null, context.cacheDir)
        try {
            part.outputStream().use { b.compress(if (clear) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG, 87, it) }
            return Triple(store.addFile(part.inputStream(), if (clear) "png" else "jpg"), b.width, b.height)
        } finally {
            part.delete()
        }
    }
    fun file(uri: Uri): String {
        val name = name(uri)
        val source = context.contentResolver.openInputStream(uri) ?: throw java.io.IOException("Diese Datei lässt sich nicht lesen.")
        return store.addFile(source, name.substringAfterLast('.', MimeTypeMap.getSingleton().getExtensionFromMimeType(context.contentResolver.getType(uri)) ?: "bin"))
    }
}
