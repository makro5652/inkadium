package de.inkadium.app

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject

/** Tools as they were last used. With "kept" they are the same on every page and after a restart. */
class Desk(private val kept: SharedPreferences? = null) {
    private val old = runCatching { JSONObject(kept?.getString("stifte", null) ?: "{}") }.getOrDefault(JSONObject())
    val pens = pens().onEach { p ->
        old.obj(p.name)?.let { o ->
            o.text("color")?.takeIf { Regex("[0-9A-F]{6}").matches(it) }?.let { p.color = it }
            o.optDouble("width").takeIf { it in p.sizes }?.let { p.width = it }
        }
    }
    var pen by mutableStateOf(pens.firstOrNull { it.name == old.text("pen") } ?: pens[0])
    var tool by mutableStateOf(Tool.Hand)
    var shape by mutableStateOf(old.text("shape")?.takeIf { it in shapeKinds } ?: shapeKinds[0])
    var wholeStrokes by mutableStateOf(old.optBoolean("whole"))
    /** Once a pen was used, fingers only move the sheet. */
    var penOnly by mutableStateOf(old.optBoolean("penOnly"))
    /** Objects to insert again, also on another page. */
    var clip by mutableStateOf(emptyList<Item>())
    fun save() {
        val j = JSONObject().put("pen", pen.name).put("shape", shape).put("whole", wholeStrokes).put("penOnly", penOnly)
        for (p in pens) j.put(p.name, JSONObject().put("color", p.color).put("width", p.width))
        kept?.edit()?.putString("stifte", j.toString())?.apply()
    }
}

// MARK: Clipboard

private const val label = "Inkadium"
/** Texts also go to the clipboard of the device, for other apps. Whoever copied last wins when inserting. */
fun Editor.copy(context: Context, cut: Boolean = false) {
    val list = chosen
    if (list.isEmpty()) return
    if (cut && page.readOnly != null) { items { it }; return }
    desk.clip = list
    val text = list.filter { it.kind == "Text" }.joinToString("\n") { it.value }
    context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText(label, text))
    if (cut) remove()
}
/** Pictures of the clipboard are handed to "picture", everything else is inserted at "at". */
fun Editor.paste(context: Context, at: Pt, say: (String) -> Unit, picture: (Uri) -> Unit) {
    val board = context.getSystemService(ClipboardManager::class.java)
    val seen = board.primaryClip
    if (desk.clip.isNotEmpty() && (seen == null || seen.description?.label == label)) {
        val m = Box.hull(desk.clip)!!.middle
        add(copies(desk.clip, 0.0).map { it.moved(at.x - m.x, at.y - m.y).edit { remove("locked") } }, true)
        return
    }
    val first = seen?.takeIf { it.itemCount > 0 }?.getItemAt(0)
    val uri = first?.uri?.takeIf { foreign(context, it) && context.contentResolver.getType(it)?.startsWith("image/") == true }
    val text = first?.text?.toString()?.trim().orEmpty()
    if (uri != null) picture(uri) else if (text.isNotEmpty()) add(listOf(wordsItem(text, at)), true) else say("Die Zwischenablage ist leer.")
}
fun wordsItem(text: String, at: Pt): Item = Texts.fitted(textItem(at).edit { put("value", text.take(20000)) }).let { it.moved(-it.box.w / 2, 0.0) }
/** Only what another app offers. Nobody may make this app read its own files or a path. */
private fun foreign(context: Context, uri: Uri) = uri.scheme == "content" && uri.authority?.substringAfter('@')?.startsWith(context.packageName) == false

// MARK: From other apps

class Incoming(val files: List<Uri>, val text: String)
fun incoming(context: Context, i: Intent): Incoming? {
    if (i.action != Intent.ACTION_SEND && i.action != Intent.ACTION_SEND_MULTIPLE) return null
    @Suppress("DEPRECATION") val files = runCatching {
        val streams = if (i.action == Intent.ACTION_SEND) listOfNotNull(i.getParcelableExtra<android.os.Parcelable>(Intent.EXTRA_STREAM) as? Uri)
            else i.getParcelableArrayListExtra<android.os.Parcelable>(Intent.EXTRA_STREAM)?.filterIsInstance<Uri>().orEmpty()
        streams.filter { foreign(context, it) }.take(30)
    }.getOrDefault(emptyList())
    val text = runCatching { i.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.trim() }.getOrNull().orEmpty()
    return if (files.isEmpty() && text.isEmpty()) null else Incoming(files, text)
}
/** Makes new pages at the end of a notebook. Returns the first one. */
fun Core.receive(context: Context, x: Incoming, book: String): String {
    var first: String? = null
    fun end() = store.tree(book).all().lastOrNull() ?: ""
    val pictures = ArrayList<Item>()
    var y = 90.0
    if (x.text.isNotEmpty()) wordsItem(x.text, Pt(250.0, y)).let { pictures += it; y = it.bounds.b + 24 }
    for (u in x.files) {
        val name = output.name(u)
        if (context.contentResolver.getType(u) == "application/pdf" || name.endsWith(".pdf", true)) {
            val (asset, sizes) = pdf(u)
            store.addSheets(book, book, end(), pdfSheets(asset, name.removeSuffix(".pdf"), sizes)).let { if (first == null) first = it }
        } else {
            val (asset, w, h) = output.image(u)
            val k = minOf(1.0, 500.0 / w)
            pictures += Item.make("Bild", Box(40.0, y, w * k, h * k)) { put("asset", asset).put("value", name) }
            y += h * k + 24
        }
    }
    if (pictures.isNotEmpty()) {
        val p = store.addPage(book, book, null)
        Editor(store, store.open(p)!!, say = ::say).add(pictures)
        store.close()
        if (first == null) first = p
    }
    return first ?: throw IllegalStateException("Damit kann Inkadium nichts anfangen.")
}
@Composable
fun ReceiveDialog(core: Core, x: Incoming) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    val close = { if (!busy) core.incoming = null }
    fun put(book: () -> String) {
        busy = true
        scope.launch {
            // The page that is open keeps what was drawn, then the new one takes its place.
            runCatching { core.showing = false; core.leaving?.invoke(); val b = book(); while (core.path.size > 1) core.path.removeAt(core.path.size - 1); b to withContext(Dispatchers.IO) { core.receive(context, x, b) } }
                .onSuccess { (b, p) -> core.go(Place.Pages(b)); core.go(Place.Sheet(p)) }.onFailure { core.say(it.message?.takeIf { _ -> it is IllegalStateException } ?: "Das ließ sich nicht übernehmen.") }
            busy = false
            core.incoming = null
        }
    }
    AlertDialog(close, {}, dismissButton = { TextButton(close, enabled = !busy) { Text("Abbrechen") } }, title = { Text("In welches Heft?") }, text = {
        Column {
            Text(if (x.files.isEmpty()) "Der Text kommt auf eine neue Seite." else if (x.files.size == 1) "Die Datei kommt auf eine neue Seite." else "${x.files.size} Dateien kommen auf neue Seiten.", color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (busy) LinearProgressIndicator(Modifier.fillMaxWidth().padding(top = 12.dp))
            else LazyColumn(Modifier.padding(top = 8.dp)) {
                items(core.store.library(), { it.id }) { b -> ListItem({ Text(core.store.title(b.id)) }, Modifier.clickable { put { b.id } }, leadingContent = { Icon(Icons.Default.Book, null, tint = Color(core.store.color(b.id))) }, colors = ListItemDefaults.colors(containerColor = Color.Transparent)) }
                item { ListItem({ Text("Neues Heft „Sammlung“") }, Modifier.clickable { put { core.store.addBook("Sammlung").also { b -> core.store.tree(b).all().forEach { p -> core.store.remove(p) } } } }, leadingContent = { Icon(Icons.Default.Add, null) }, colors = ListItemDefaults.colors(containerColor = Color.Transparent)) }
            }
        }
    })
}
