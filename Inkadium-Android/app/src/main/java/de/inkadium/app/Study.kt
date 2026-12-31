package de.inkadium.app

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.MediaRecorder
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.content.ContextCompat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import kotlin.math.abs
import kotlin.math.min

// MARK: Pictures

/** The part of the unit square after dragging from "a" to "b". A side of 0 stays, both 0 move the whole part. */
fun cropDrag(r: Box, sx: Int, sy: Int, dx: Double, dy: Double): Box {
    if (sx == 0 && sy == 0) return Box((r.x + dx).coerceIn(0.0, 1 - r.w), (r.y + dy).coerceIn(0.0, 1 - r.h), r.w, r.h)
    fun side(s: Int, lo: Double, hi: Double, d: Double): Pair<Double, Double> {
        val least = min(0.05, hi - lo)
        return when { s < 0 -> (lo + d).coerceIn(0.0, hi - least) to hi; s > 0 -> lo to (hi + d).coerceIn(lo + least, 1.0); else -> lo to hi }
    }
    val (x, r1) = side(sx, r.x, r.r, dx)
    val (y, b1) = side(sy, r.y, r.b, dy)
    return Box(x, y, r1 - x, b1 - y)
}
@Composable
fun CropDialog(core: Core, t: Item, close: () -> Unit, done: (Box) -> Unit) {
    var part by remember { mutableStateOf(t.crop) }
    var failed by remember { mutableStateOf(false) }
    val picture by produceState<Bitmap?>(null) { value = withContext(Dispatchers.IO) { (core.media.now(t.asset, t.index) as? Picture.Ready)?.bitmap }; failed = value == null }
    // The picture keeps the shape it has on the sheet.
    val shape = t.whole.let { (it.w * abs(t.sx)) / (it.h * abs(t.sy)) }
    Dialog(close, DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.fillMaxSize()) {
            Column(Modifier.fillMaxSize().safeDrawingPadding()) {
                Row(Modifier.fillMaxWidth().padding(4.dp), verticalAlignment = Alignment.CenterVertically) {
                    IconButton(close) { Icon(Icons.Default.Close, "Abbrechen") }
                    Text("Zuschneiden", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                    TextButton({ part = Box(0.0, 0.0, 1.0, 1.0) }) { Text("Ganzes Bild") }
                    Button({ close(); done(part) }, enabled = picture != null) { Text("Fertig") }
                }
                Text(if (failed) "Dieses Bild fehlt auf diesem Gerät." else "Ecken und Seiten ziehen. In der Mitte ziehen verschiebt den Ausschnitt.", Modifier.padding(16.dp, 4.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
                BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().padding(28.dp), Alignment.Center) {
                    val w = minOf(maxWidth, maxHeight * shape.toFloat())
                    Canvas(Modifier.size(w, w / shape.toFloat()).semantics { contentDescription = "Ausschnitt" }.pointerInput(Unit) {
                        val reach = 34.dp.toPx()
                        awaitEachGesture {
                            val down = awaitFirstDown()
                            val from = part
                            fun near(v: Float, lo: Double, hi: Double, size: Int): Int {
                                val (a, b) = abs(v - lo * size) to abs(v - hi * size)
                                val inner = min(reach.toDouble(), (hi - lo) * size / 3)
                                return if (a <= b && a <= if (v < lo * size) reach.toDouble() else inner) -1 else if (b < a && b <= if (v > hi * size) reach.toDouble() else inner) 1 else 0
                            }
                            val p = down.position
                            val (sx, sy) = near(p.x, from.x, from.r, size.width) to near(p.y, from.y, from.b, size.height)
                            down.consume()
                            drag(down.id) { c -> c.consume(); part = cropDrag(from, sx, sy, (c.position.x - p.x) / size.width.toDouble(), (c.position.y - p.y) / size.height.toDouble()) }
                        }
                    }) {
                        val b = picture ?: return@Canvas
                        drawImage(b.asImageBitmap(), IntOffset.Zero, IntSize(b.width, b.height), IntOffset.Zero, IntSize(size.width.toInt(), size.height.toInt()))
                        val (x, y) = (part.x * size.width).toFloat() to (part.y * size.height).toFloat()
                        val (pw, ph) = (part.w * size.width).toFloat() to (part.h * size.height).toFloat()
                        val dim = Color(0x99000000)
                        drawRect(dim, Offset.Zero, Size(size.width, y))
                        drawRect(dim, Offset(0f, y + ph), Size(size.width, size.height - y - ph))
                        drawRect(dim, Offset(0f, y), Size(x, ph))
                        drawRect(dim, Offset(x + pw, y), Size(size.width - x - pw, ph))
                        drawRect(Color(0xFF087FE8), Offset(x, y), Size(pw, ph), style = Stroke(2.dp.toPx()))
                        for (i in 0..2) for (j in 0..2) if (i != 1 || j != 1) {
                            val m = Offset(x + pw * i / 2, y + ph * j / 2)
                            drawCircle(Color.White, 8.dp.toPx(), m)
                            drawCircle(Color(0xFF087FE8), 8.dp.toPx(), m, style = Stroke(2.dp.toPx()))
                        }
                    }
                }
            }
        }
    }
}
@Composable
fun StretchDialog(close: () -> Unit, done: (Double, Double) -> Unit) {
    var w by rememberSaveable { mutableStateOf("100") }
    var h by rememberSaveable { mutableStateOf("100") }
    fun number(s: String) = s.replace(',', '.').toDoubleOrNull()?.takeIf { it in 2.0..5000.0 }
    AlertDialog(close, { TextButton({ close(); done(number(w)!! / 100, number(h)!! / 100) }, enabled = number(w) != null && number(h) != null) { Text("Anwenden") } }, dismissButton = { TextButton(close) { Text("Abbrechen") } }, title = { Text("Strecken oder stauchen") }, text = {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("100 ist die jetzige Größe. Schneller geht es mit den eckigen Griffen an den Seiten des Objekts.")
            for ((label, value, set) in listOf(Triple("Breite in Prozent", w) { s: String -> w = s }, Triple("Höhe in Prozent", h) { s: String -> h = s }))
                OutlinedTextField(value, { set(it.take(7)) }, label = { Text(label) }, singleLine = true, isError = number(value) == null, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal))
        }
    })
}

// MARK: Recording

/** Records one sound. The microphone stops when the app is no longer seen. Android may take a while for it, so the screen never waits. */
class Recorder(private val context: Context, private val store: Store) {
    var running by mutableStateOf(false)
        private set
    private val main = android.os.Handler(android.os.Looper.getMainLooper())
    // Start and stop follow each other here, whatever takes how long.
    private val worker = java.util.concurrent.Executors.newSingleThreadExecutor()
    private class Tape(val recorder: MediaRecorder, val file: File)
    private var tape: Tape? = null

    fun start(failed: (String) -> Unit) {
        if (running) return
        running = true
        worker.execute {
            val f = File.createTempFile("aufnahme", ".m4a", context.cacheDir)
            @Suppress("DEPRECATION") val r = if (android.os.Build.VERSION.SDK_INT >= 31) MediaRecorder(context) else MediaRecorder()
            try {
                r.setAudioSource(MediaRecorder.AudioSource.MIC)
                r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                r.setAudioEncodingBitRate(96000)
                r.setAudioSamplingRate(44100)
                r.setOutputFile(f.path)
                r.prepare()
                r.start()
                tape = Tape(r, f)
            } catch (e: Exception) {
                r.release()
                f.delete()
                main.post { running = false; failed("Das Mikrofon ist gerade nicht verfügbar.") }
            }
        }
    }
    /** Runs on the worker. The asset of the finished sound, null if nothing was recorded. */
    private fun finish(): String? {
        val t = tape ?: return null
        tape = null
        val good = runCatching { t.recorder.stop() }.isSuccess
        t.recorder.release()
        return try { if (good && t.file.length() > 0) store.addFile(t.file.inputStream(), "m4a") else null } finally { t.file.delete() }
    }
    fun stop(done: (String?) -> Unit) {
        if (!running) return
        running = false
        worker.execute { val asset = runCatching(::finish).getOrNull(); main.post { done(asset) } }
    }
    /** When the page is left: waits, so that the sound still gets its place. */
    fun stopNow(): String? {
        if (!running) return null
        running = false
        return runCatching { worker.submit<String?>(::finish).get(4, java.util.concurrent.TimeUnit.SECONDS) }.getOrNull()
    }
}
/** Asks for the microphone if needed and starts. */
@Composable
fun rememberRecording(core: Core, start: () -> Unit): () -> Unit {
    val context = LocalContext.current
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok -> if (ok) core.attempt(start) else core.say("Ohne Zugriff auf das Mikrofon geht keine Aufnahme. Ändern lässt sich das in den Einstellungen von Android.") }
    return { if (ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) core.attempt(start) else ask.launch(Manifest.permission.RECORD_AUDIO) }
}

// MARK: Cards

/** One card in each line, question and answer apart by a tab, a semicolon or a dash with spaces. Second: lines without an answer. */
fun cardLines(text: String): Pair<List<Pair<String, String>>, List<String>> {
    val rest = ArrayList<String>()
    val cards = text.lines().filter { it.isNotBlank() }.mapNotNull { line ->
        val cut = Regex("\\t").find(line) ?: Regex(";| [|–—-] ").find(line)
        val front = cut?.let { line.substring(0, it.range.first).trim() }.orEmpty()
        val back = cut?.let { line.substring(it.range.last + 1).trim() }.orEmpty()
        if (front.isEmpty() || back.isEmpty()) { rest += line; null } else front.take(5000) to back.take(5000)
    }
    return cards to rest
}

/** Texts and tables of a page as lines for cards. Of a table the first column asks, the others answer. */
fun cardText(items: List<Item>) = items.joinToString("\n") { t ->
    if (t.kind != "Tabelle") t.value
    else t.value.lines().map { l -> l.split("|").map { it.trim() } }.filter { l -> l.any { it.isNotEmpty() } }.joinToString("\n") { it[0] + "\t" + it.drop(1).filter { c -> c.isNotEmpty() }.joinToString(" · ") }
}
@Composable
fun CardsScreen(core: Core, bar: SnackbarHostState, book: String, draft: String = "") {
    core.tick
    val every = core.store.cards(book)
    val left = every.filter { it.second.obj("card")?.optBoolean("known") != true }
    var only by rememberSaveable { mutableStateOf(false) }
    // With nothing left to learn all cards are shown again.
    val cards = if (only && left.isNotEmpty()) left else every
    var i by rememberSaveable { mutableIntStateOf(0) }
    var open by rememberSaveable { mutableStateOf(false) }
    var adding by rememberSaveable { mutableStateOf(false) }
    var gone by remember { mutableStateOf(false) }
    var several by rememberSaveable { mutableStateOf(draft.isNotEmpty()) }
    val at = i.coerceIn(0, maxOf(0, cards.size - 1))
    Scaffold(topBar = { Bar(core, "Lernkarten") { IconButton({ several = true }) { Icon(Icons.Default.PostAdd, "Mehrere Karten einfügen") } } }, snackbarHost = { SnackbarHost(bar) }, floatingActionButton = { ExtendedFloatingActionButton({ Text("Neue Karte") }, { Icon(Icons.Default.Add, "Neue Karte") }, { adding = true }) }) { inside ->
        Column(Modifier.fillMaxSize().padding(inside).padding(20.dp).padding(bottom = 72.dp), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
            val c = cards.getOrNull(at)?.second?.obj("card")
            if (c == null) { Text("Lege die erste Karte für „${core.store.title(book)}“ an.", Modifier.padding(top = 40.dp)); return@Column }
            val known = c.optBoolean("known")
            Text("${at + 1} von ${cards.size} · ${every.size - left.size} von ${every.size} gewusst", color = MaterialTheme.colorScheme.onSurfaceVariant)
            FilterChip(only && left.isNotEmpty(), { only = !only; i = 0; open = false }, { Text("Nur offene Karten") }, enabled = left.isNotEmpty())
            Box(Modifier.weight(1f).fillMaxWidth().background(if (open) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainerHigh, RoundedCornerShape(18.dp)).clickable(onClickLabel = if (open) "Frage zeigen" else "Antwort zeigen") { open = !open }.verticalScroll(rememberScrollState()).padding(24.dp), Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(if (open) "Antwort" else "Frage", color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.labelLarge)
                    Text(c.text(if (open) "back" else "front") ?: "", Modifier.padding(top = 12.dp), style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center)
                }
            }
            Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                IconButton({ gone = true }) { Icon(Icons.Default.Delete, "Karte löschen") }
                OutlinedButton({ core.attempt { cards[at].let { (id, b) -> core.store.putCard(book, id, b.with { put("card", c.with { put("known", !known) }) }) } }; open = false }) { Text(if (known) "Wiederholen" else "Gewusst") }
                Button({ i = (at + 1) % cards.size; open = false }) { Text("Weiter") }
            }
        }
    }
    if (gone) Confirm("Karte löschen?", "Sie verschwindet beim Abgleich auch auf den anderen Geräten.", "Löschen", { gone = false }) { core.attempt { core.store.putCard(book, cards[at].first, null) }; open = false }
    if (several) {
        var text by rememberSaveable { mutableStateOf(if (every.isEmpty() || draft.isNotEmpty()) draft else "") }
        val (list, rest) = cardLines(text)
        val shut = { several = false }
        AlertDialog(shut, { TextButton({
            core.attempt { core.store.addCards(book, list); core.say(if (list.size == 1) "Eine Karte angelegt." else "${list.size} Karten angelegt.") }
            open = false
            // Lines without an answer stay to be completed.
            if (rest.isEmpty()) shut() else text = rest.joinToString("\n")
        }, enabled = list.isNotEmpty()) { Text(if (list.size == 1) "1 Karte anlegen" else "${list.size} Karten anlegen") } }, dismissButton = { TextButton(shut) { Text("Schließen") } }, title = { Text("Mehrere Karten") }, text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("Eine Karte je Zeile: Frage; Antwort. Auch zwei Spalten aus einer Tabelle lassen sich einfügen.")
                OutlinedTextField(text, { text = it.take(100000) }, label = { Text("Karten") }, minLines = 5, maxLines = 10)
                if (rest.isNotEmpty() && text.isNotBlank()) Text(if (rest.size == 1) "Eine Zeile hat keine Antwort." else "${rest.size} Zeilen haben keine Antwort.", color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        })
    }
    if (adding) {
        var front by rememberSaveable { mutableStateOf("") }
        var back by rememberSaveable { mutableStateOf("") }
        val shut = { adding = false }
        AlertDialog(shut, { TextButton({
            shut()
            core.attempt { core.store.addCard(book, front.trim(), back.trim()); only = false; i = core.store.cards(book).size - 1; open = false }
        }, enabled = front.isNotBlank() && back.isNotBlank()) { Text("Anlegen") } }, dismissButton = { TextButton(shut) { Text("Abbrechen") } }, title = { Text("Neue Karte") }, text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(front, { front = it.take(5000) }, label = { Text("Frage") }, minLines = 2)
                OutlinedTextField(back, { back = it.take(5000) }, label = { Text("Antwort") }, minLines = 2)
            }
        })
    }
}

// MARK: Templates and versions

/** "Vorlage" or "Version". Both stay on this device, like in the web app. */
@Composable
fun KeptDialog(core: Core, kind: String, page: String, book: String, close: () -> Unit) {
    core.tick
    val list = core.store.kept(kind, if (kind == "Version") page else null)
    var naming by remember { mutableStateOf(false) }
    if (naming) Ask(if (kind == "Version") "Version sichern" else "Als Vorlage sichern", core.store.title(page), close = { naming = false }) { name -> core.attempt { core.store.keep(kind, name, page); core.say("$kind gesichert, nur auf diesem Gerät.") } }
    else AlertDialog(close, { TextButton(close) { Text("Schließen") } }, dismissButton = { TextButton({ naming = true }) { Text("Diese Seite sichern") } }, title = { Text(if (kind == "Version") "Versionen dieser Seite" else "Vorlagen") }, text = {
        Column {
            Text(if (kind == "Version") "Eine Version öffnet sich als Kopie hinter dieser Seite. Das Original bleibt." else "Eine Vorlage wird als neue Seite hinter dieser eingefügt.", color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (list.isEmpty()) Text("Noch nichts gesichert.", Modifier.padding(top = 12.dp))
            LazyColumn { items(list, { it.id }) { k ->
                ListItem({ Text(k.title) }, Modifier.clickable { close(); core.attempt { core.turn(core.store.unpack(k, book, page)) } }, supportingContent = { Text(java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.SHORT, java.text.DateFormat.SHORT, java.util.Locale.GERMANY).format(k.at)) },
                    trailingContent = { IconButton({ core.store.dropKept(k) }) { Icon(Icons.Default.Delete, "${k.title} löschen") } }, colors = ListItemDefaults.colors(containerColor = Color.Transparent))
            } }
        }
    })
}
