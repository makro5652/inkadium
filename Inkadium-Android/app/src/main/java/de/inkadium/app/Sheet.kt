package de.inkadium.app

import android.content.Intent
import android.media.MediaPlayer
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.*
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

val inkColors = listOf("000000", "0033A0", "DA291C", "00843D", "8031A7", "F28C00", "00877A", "7A4A22", "5F6875", "FFFFFF")
val markColors = listOf("FFCF12", "8DE08A", "F5A3CF", "7EC8E3", "FFA94D")

/** Dialogs above the sheet. */
private sealed interface Over {
    class Words(val item: Item, val isNew: Boolean) : Over
    class Term(val item: Item?, val at: Pt) : Over
    class Cell(val item: Item, val row: Int, val col: Int, val text: String) : Over
    class Pdf(val file: Uri, val name: String, val pages: Int) : Over
    data object Link : Over
    data object Paper : Over
    data object Name : Over
    class Crop(val item: Item) : Over
    data object Stretch : Over
    class Kept(val kind: String) : Over
    data object Hand : Over
}

/** Plays the sound of a page, one at a time. */
private class Sound { var id by mutableStateOf<String?>(null); var player: MediaPlayer? = null; fun stop() { player?.release(); player = null; id = null } }

@Composable
fun SheetScreen(core: Core, bar: SnackbarHostState, id: String) {
    val live = remember { core.store.open(id) }
    if (live == null) { LaunchedEffect(Unit) { core.showing = false; core.say("Diese Seite gibt es nicht mehr."); core.back() }; return }
    val editor = remember { Editor(core.store, live, core.desk, core::say) }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val sheet = remember { SheetView(context, editor, core.media, core.views) }
    var over by remember { mutableStateOf<Over?>(null) }
    var more by remember { mutableStateOf(false) }
    val sound = remember { Sound() }
    val tape = remember { Recorder(context, core.store) }
    fun keepTape(a: String?) = a?.let { editor.add(listOf(Item.make("Audio", around(sheet.spot(), 288.0, 56.0)) { put("asset", a).put("value", "Aufnahme " + java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.SHORT, java.text.DateFormat.SHORT, java.util.Locale.GERMANY).format(System.currentTimeMillis())) }), always = true) }
    val record = rememberRecording(core) { sound.stop(); tape.start(core::say) }
    DisposableEffect(Unit) {
        val leave = { keepTape(tape.stopNow()); Unit }
        core.leaving = leave
        onDispose { runCatching(leave); core.leaving = null; core.desk.save(); sound.stop(); if (core.store.live !== live) core.store.settle(live); core.store.flush() }
    }
    val showing = core.showing
    var dim by remember { mutableStateOf(false) }
    ShowEffect(showing, tape.running)
    var shown by remember { mutableStateOf(false) }
    LaunchedEffect(showing) {
        sheet.guest = showing
        sheet.laser = false
        // Turning a page keeps the tool, starting and ending the presentation does not.
        if (showing || shown) editor.tool = Tool.Hand
        shown = showing
        editor.selection = emptySet()
        editor.refresh()
    }
    LaunchedEffect(Unit) { core.seen(id) }
    // Something arrived from another device, or the page is gone.
    LaunchedEffect(core.tick) { if (core.store.live !== live) { if (core.path.last() == Place.Sheet(id)) { core.showing = false; core.say("Die Seite wurde auf einem anderen Gerät gelöscht oder verschoben."); core.back() } } else editor.refresh() }
    editor.tick
    val book = core.store.entry(id)?.book ?: return
    val list = core.store.tree(book).all()
    val n = list.indexOf(id)
    fun next() = core.write(core.store.addPage(book, core.store.tree(book).home(id), null, editor.page.paper, editor.page.grid, id))

    fun work(text: String, run: suspend () -> Unit) = scope.launch { core.say(text); runCatching { run() }.onFailure { core.say(it.message ?: "Das hat nicht geklappt.") } }
    fun open(t: Item, at: Pt) {
        when (t.kind) {
            "Text" -> if (editor.page.readOnly != null || editor.page.fixed(t)) core.say(editor.page.readOnly ?: "Dieser Text ist gesperrt.") else over = if (t.isText) Over.Words(t, false) else Over.Term(t, at)
            "Tabelle" -> if (editor.page.readOnly == null && !editor.page.fixed(t)) Grid.of(t).let { g -> g.at(t, at)?.let { (r, c) -> over = Over.Cell(t, r, c, g.cells[r][c].value) } }
            "Link" -> if (t.value.startsWith("notizwerk://")) t.value.drop(12).low().let { to -> if (core.store.entry(to)?.kind == "page") core.turn(to) else core.say("Diese Seite gibt es hier nicht.") }
            else if (Regex("^(https?|mailto):", RegexOption.IGNORE_CASE).containsMatchIn(t.value)) runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(t.value))) }.onFailure { core.say("Dafür fehlt eine passende App.") }
            else core.say("Dieser Link lässt sich nicht öffnen.")
            "Audio" -> if (sound.id == t.id) sound.stop() else scope.launch {
                sound.stop()
                runCatching {
                    val f = withContext(Dispatchers.IO) { core.sync.load(core.store.hash(t.asset) ?: error("Diese Aufnahme fehlt.")) }
                    sound.player = MediaPlayer().apply { setDataSource(f.path); setOnCompletionListener { sound.stop() }; prepare(); start() }
                    sound.id = t.id
                }.onFailure { sound.stop(); core.say("Diese Aufnahme lässt sich gerade nicht abspielen.") }
            }
            "Datei" -> scope.launch {
                runCatching { withContext(Dispatchers.IO) { core.output.copy(core.sync.load(core.store.hash(t.asset) ?: error("Diese Datei fehlt.")), t.value.ifEmpty { t.asset }) }.let { context.startActivity(core.output.view(it)) } }.onFailure { core.say(it.message ?: "Diese Datei lässt sich nicht öffnen.") }
            }
        }
    }
    sheet.open = ::open
    sheet.newText = { at -> editor.blocked?.let(core::say) ?: run { over = Over.Words(textItem(at), true) } }

    // MARK: Things from outside

    fun picture(uri: Uri, name: String) = work("Bild wird eingefügt …") {
        val (asset, w, h) = withContext(Dispatchers.IO) { core.output.image(uri) }
        editor.add(listOf(Item.make("Bild", around(sheet.spot(), w.toDouble(), h.toDouble(), Pt(400.0, 480.0))) { put("asset", asset).put("value", name) }), true)
    }
    val photo = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { ok -> if (ok) picture(core.output.camera(false).second, "Foto.jpg") }
    val images = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(10)) { l -> l.forEach { picture(it, core.output.name(it)) } }
    val files = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) work("Datei wird gelesen …") {
            val name = core.output.name(uri)
            if (context.contentResolver.getType(uri) == "application/pdf" || name.endsWith(".pdf", true)) {
                val pages = withContext(Dispatchers.IO) { runCatching { context.contentResolver.openFileDescriptor(uri, "r")!!.use { d -> android.graphics.pdf.PdfRenderer(d).use { it.pageCount } } }.getOrElse { error("Diese PDF-Datei lässt sich nicht lesen.") } }
                over = Over.Pdf(uri, name.substringBeforeLast('.'), pages)
            } else {
                val asset = withContext(Dispatchers.IO) { core.output.file(uri) }
                editor.add(listOf(Item.make("Datei", around(sheet.spot(), 304.0, 56.0)) { put("asset", asset).put("value", name) }), true)
            }
        }
    }

    Scaffold(
        snackbarHost = { SnackbarHost(bar) }, contentWindowInsets = WindowInsets.safeDrawing.exclude(WindowInsets.ime),
        topBar = {
            if (!showing) Surface(color = MaterialTheme.colorScheme.surfaceContainer) {
                Row(Modifier.fillMaxWidth().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal)).height(52.dp), verticalAlignment = Alignment.CenterVertically) {
                    IconButton(core::back) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Zurück") }
                    Column(Modifier.weight(1f).clickable(onClickLabel = "Seite umbenennen") { over = Over.Name }) {
                        Text(editor.page.name.ifEmpty { "Ohne Titel" }, maxLines = 1, overflow = TextOverflow.Ellipsis, fontWeight = FontWeight.SemiBold)
                        Text(core.store.title(book) + if (n >= 0) " · ${n + 1} von ${list.size}" else "", maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    IconButton({ editor.undo() }, enabled = editor.canUndo) { Icon(Icons.AutoMirrored.Filled.Undo, "Rückgängig") }
                    IconButton({ editor.undo(true) }, enabled = editor.canRedo) { Icon(Icons.AutoMirrored.Filled.Redo, "Wiederholen") }
                    Box {
                        IconButton({ more = true }) { Icon(Icons.Default.MoreVert, "Weitere Funktionen") }
                        DropdownMenu(more, { more = false }) {
                            @Composable fun line(text: String, icon: ImageVector, on: Boolean = true, run: () -> Unit) = DropdownMenuItem({ Text(text) }, { more = false; core.attempt(run) }, enabled = on, leadingIcon = { Icon(icon, null) })
                            line("Vorige Seite", Icons.AutoMirrored.Filled.NavigateBefore, n > 0) { core.turn(list[n - 1]) }
                            line("Nächste Seite", Icons.AutoMirrored.Filled.NavigateNext, n >= 0 && n < list.size - 1) { core.turn(list[n + 1]) }
                            line("Neue Seite dahinter", Icons.Default.NoteAdd) { next() }
                            HorizontalDivider()
                            line("Präsentationsmodus", Icons.Default.Slideshow) { core.showing = true }
                            line("Vorlagen", Icons.Default.DashboardCustomize) { over = Over.Kept("Vorlage") }
                            line("Versionen", Icons.Default.History) { over = Over.Kept("Version") }
                            if (core.api.signedIn && core.courses.staff) line("In einem Kurs verteilen", Icons.Default.School) { over = Over.Hand }
                            HorizontalDivider()
                            line("Ganze Breite", Icons.Default.FitScreen) { sheet.fit() }
                            line("Papier und Raster", Icons.Default.GridOn) { over = Over.Paper }
                            line("Objekte entsperren", Icons.Default.LockOpen) { editor.unlockAll() }
                            HorizontalDivider()
                            fun share(make: () -> java.io.File) = work("Wird vorbereitet …") { val f = withContext(Dispatchers.IO) { core.store.flush(); make() }; context.startActivity(core.output.share(f)) }
                            line("Seite als PDF teilen", Icons.Default.PictureAsPdf) { share { core.output.pdf(listOf(id), editor.page.name) } }
                            line("Heft als PDF teilen", Icons.Default.PictureAsPdf) { share { core.output.pdf(list, core.store.title(book)) } }
                            line("Seite als Bild teilen", Icons.Default.Image) { share { core.output.png(id, editor.page.name) } }
                        }
                    }
                }
            }
        },
        bottomBar = { if (showing) ShowBar(core, sheet, editor, n, list, { dim = true }) else Tools(editor, onRecord = record, onPhoto = { runCatching { photo.launch(core.output.camera(true).second) }.onFailure { core.say("Keine Kamera-App gefunden.") } }, onPicture = { images.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }, onPaste = { editor.paste(context, sheet.spot(), core::say) { picture(it, "Bild") } }, onFile = { files.launch(arrayOf("*/*")) }, onTerm = { over = Over.Term(null, sheet.spot()) }, onLink = { over = Over.Link }, onTable = {
            val t = Item.make("Tabelle", Box(0.0, 0.0, 414.0, 102.0), Ink.base())
            editor.add(listOf(Grid.with(t, Grid.of(t).j).let { it.moved(sheet.spot().x - it.box.w / 2, sheet.spot().y - it.box.h / 2) }), true)
        }) },
    ) { inside ->
        Box(Modifier.fillMaxSize().padding(inside).clip(RoundedCornerShape(0.dp))) {
            AndroidView({ sheet }, Modifier.fillMaxSize().semantics { contentDescription = "Seite ${editor.page.name}" })
            editor.page.readOnly?.let { Text(it, Modifier.fillMaxWidth().background(Color(0xFFFBE9C1)).padding(14.dp, 8.dp), color = Color(0xFF5C4300), style = MaterialTheme.typography.bodySmall) }
            if (tape.running) Button({ tape.stop { a -> if (a == null) core.say("Es wurde nichts aufgenommen.") else keepTape(a) } }, Modifier.align(Alignment.BottomCenter).padding(12.dp), colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.error)) { Icon(Icons.Default.Stop, null); Text("Aufnahme läuft · beenden") }
            sound.id?.let { FilledTonalButton(sound::stop, Modifier.align(Alignment.TopCenter).padding(8.dp)) { Icon(Icons.Default.Stop, null); Text("Aufnahme beenden") } }
            if (editor.chosen.isNotEmpty() && !showing) SelectionBar(editor, Modifier.align(Alignment.TopCenter), { over = Over.Crop(it) }, { over = Over.Stretch }, { core.go(Place.Cards(book, it)) }) { t -> open(t, t.box.middle) }
            if (!showing && n >= 0 && editor.chosen.isEmpty()) Surface(Modifier.align(Alignment.BottomEnd).padding(10.dp), RoundedCornerShape(24.dp), MaterialTheme.colorScheme.surfaceContainerHigh.copy(alpha = 0.92f), shadowElevation = 3.dp) {
                Row {
                    IconButton({ core.turn(list[n - 1]) }, enabled = n > 0) { Icon(Icons.AutoMirrored.Filled.NavigateBefore, "Vorige Seite") }
                    if (n < list.size - 1) IconButton({ core.turn(list[n + 1]) }) { Icon(Icons.AutoMirrored.Filled.NavigateNext, "Nächste Seite") }
                    else IconButton({ core.attempt { next() } }) { Icon(Icons.Default.NoteAdd, "Neue Seite dahinter") }
                }
            }
            if (dim && showing) Box(Modifier.fillMaxSize().background(Color.Black).clickable(onClickLabel = "Wieder zeigen") { dim = false })
        }
    }

    val shut = { over = null }
    when (val o = over) {
        is Over.Words -> WordsEditor(o.item, shut) { runs -> editor.write(o.item, runs, o.isNew).also { if (it && o.isNew && runs.any { r -> r.text.isNotBlank() }) editor.tool = Tool.Select } }
        is Over.Term -> TermEditor(o.item, shut) { text, size ->
            if (o.item == null) { editor.add(listOf(formulaItem(text, size, o.at)), true) }
            else editor.replace(o.item) { if (it.j.optBoolean("formula")) formulaItem(text, it.ink.width, o.at, it) else null }
        }
        is Over.Cell -> Ask("Zelle ${'A' + o.col % 26}${o.row + 1}", o.text, empty = true, lines = 3, close = shut,
            save = { text -> editor.replace(o.item) { Grid.of(it).written(it, o.item, o.row, o.col, text) } })
        is Over.Pdf -> {
            fun insert(separate: Boolean) {
                shut()
                work("PDF wird eingefügt …") {
                    val pdf = withContext(Dispatchers.IO) { core.pdf(o.file) }
                    val node = core.store.tree(book).home(id)
                    core.turn(core.store.addSheets(book, id, pdf.pages(node, o.name, separate)))
                }
            }
            AlertDialog(shut, title = { Text("PDF einfügen") }, text = { Text(o.name) },
                confirmButton = {
                    Column {
                        Button({ insert(false) }) { Text(if (o.pages == 1) "Als eine Seite · 1 Blatt" else "Als eine Seite · ${o.pages} Blätter") }
                        if (o.pages > 1) TextButton({ insert(true) }) { Text("Als ${o.pages} einzelne Seiten") }
                        TextButton({ shut(); work("PDF wird eingefügt …") {
                            val pdf = withContext(Dispatchers.IO) { core.pdf(o.file, firstOnly = true) }
                            val size = pdf.sizes.first()
                            editor.add(listOf(Item.make("PDF", around(sheet.spot(), size.x, size.y, Pt(420.0, 500.0))) { put("asset", pdf.asset).put("value", o.name).put("pdfCount", o.pages) }), true)
                        } }) { Text("Als Objekt") }
                    }
                })
        }
        Over.Link -> Ask("Link einfügen", "https://", "Einfügen", close = shut) { text ->
            val v = if (Regex("^[a-zA-Z]+:").containsMatchIn(text)) text else "https://$text"
            if (!Regex("^(https?://[^/\\s]+\\S*|mailto:.+)", RegexOption.IGNORE_CASE).matches(v)) core.say("Bitte eine Webadresse eingeben.")
            else editor.add(listOf(Item.make("Link", around(sheet.spot(), 330.0, 56.0)) { put("value", v).put("label", v.replace(Regex("^https?://"), "")) }), true)
        }
        Over.Paper -> PaperDialog(editor, shut) { sheet.fit() }
        Over.Name -> if (editor.page.readOnly == null) Ask("Seite umbenennen", editor.page.name, close = shut) { name -> editor.edit { Sheets.renamed(it, name) } } else { core.say(editor.page.readOnly!!); shut() }
        is Over.Crop -> CropDialog(core, o.item, shut) { part -> editor.change(listOf(o.item)) { it.cropped(part) } }
        Over.Stretch -> StretchDialog(shut, editor::stretch)
        is Over.Kept -> KeptDialog(core, o.kind, id, book, shut)
        Over.Hand -> HandOutDialog(core, id, shut)
        null -> {}
    }
}
class PdfImport(val asset: String, val sizes: List<Pt>, val texts: List<String>) {
    fun pages(node: String, name: String, separate: Boolean = false): List<Page> {
        val wide = sizes.count { it.x > it.y }
        val landscape = wide * 2 > sizes.size || wide * 2 == sizes.size && sizes.first().x > sizes.first().y
        fun page(indices: IntRange, horizontal: Boolean): Page {
            val paper = if (horizontal) "A4 Quer" else "A4 Hoch"
            val p = papers.getValue(paper)
            val title = if (separate) "$name · ${indices.first + 1}" else name
            val items = indices.mapIndexed { row, i ->
                val s = sizes[i]
                val k = minOf(p.x / s.x, p.y / s.y)
                Item.make("PDF", around(Pt(p.x / 2, (row + 0.5) * p.y), s.x * k, s.y * k)) {
                    put("asset", asset).put("index", i + 1).put("locked", true).put("value", name)
                }
            }
            val text = indices.map { texts[it] }.filter { it.isNotEmpty() }.joinToString("\n")
            return Sheets.make(node, title, paper, "Blanko").with(items).edit {
                if (items.size > 1) put("sheets", items.size)
                if (text.isNotEmpty()) put("pdfText", text)
            }
        }
        return if (separate) sizes.mapIndexed { i, s -> page(i..i, s.x > s.y) } else listOf(page(sizes.indices, landscape))
    }
}

fun Core.pdf(uri: Uri, firstOnly: Boolean = false): PdfImport {
    val asset = output.file(uri)
    return Media.pdf(store.file(store.hash(asset)!!)) { r ->
        require(r.pageCount > 0) { "Die PDF-Datei ist leer." }
        val texts = ArrayList<String>()
        val sizes = List(if (firstOnly) 1 else r.pageCount) { i ->
            r.openPage(i).use { page ->
                texts += if (!firstOnly && android.os.Build.VERSION.SDK_INT >= 35) {
                    runCatching { page.textContents.joinToString("\n") { it.text } }.getOrDefault("")
                } else ""
                Pt(page.width.toDouble(), page.height.toDouble())
            }
        }
        PdfImport(asset, sizes, texts)
    }
}

// MARK: Tools

@Composable
private fun Choice(icon: ImageVector, label: String, on: Boolean, tint: Color? = null, run: () -> Unit) = IconButton(run, Modifier.semantics { selected = on }, colors = IconButtonDefaults.iconButtonColors(containerColor = if (on) MaterialTheme.colorScheme.primary else Color.Transparent, contentColor = if (on) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant)) {
    Column(horizontalAlignment = Alignment.CenterHorizontally) { Icon(icon, label, Modifier.size(24.dp)); if (tint != null) Box(Modifier.padding(top = 1.dp).size(18.dp, 3.dp).background(tint, CircleShape)) }
}
private val eraser = ImageVector.Builder("Radierer", 24.dp, 24.dp, 24f, 24f).apply {
    val line = SolidColor(Color.Black)
    addPath(androidx.compose.ui.graphics.vector.addPathNodes("M3.5 14.5l10-10 6 6-9 9H8zM8.5 9.5l6 6M10.5 19.5H20"), stroke = line, strokeLineWidth = 2f, strokeLineJoin = androidx.compose.ui.graphics.StrokeJoin.Round, strokeLineCap = androidx.compose.ui.graphics.StrokeCap.Round)
}.build()
private val penIcons = mapOf("Füller" to Icons.Default.HistoryEdu, "Kugelschreiber" to Icons.Default.Draw, "Bleistift" to Icons.Default.Create, "Pinsel" to Icons.Default.Brush, "Filzstift" to Icons.Default.BorderColor, "Textmarker" to Icons.Default.Highlight)

/** The screen stays on, in front of a class nothing but the sheet is seen. */
@Composable
private fun ShowEffect(showing: Boolean, recording: Boolean) {
    val view = androidx.compose.ui.platform.LocalView.current
    val window = (view.context as? android.app.Activity)?.window
    DisposableEffect(showing, recording) {
        view.keepScreenOn = showing || recording
        val bars = window?.let { androidx.core.view.WindowCompat.getInsetsController(it, view) }
        if (showing) { bars?.systemBarsBehavior = androidx.core.view.WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE; bars?.hide(androidx.core.view.WindowInsetsCompat.Type.systemBars()) }
        onDispose { view.keepScreenOn = false; bars?.show(androidx.core.view.WindowInsetsCompat.Type.systemBars()) }
    }
}
@Composable
private fun ShowBar(core: Core, sheet: SheetView, editor: Editor, n: Int, list: List<String>, dark: () -> Unit) {
    var laser by remember { mutableStateOf(false) }
    fun take(t: Tool, light: Boolean = false) { editor.tool = t; laser = light; sheet.laser = light }
    Surface(color = MaterialTheme.colorScheme.surfaceContainer) {
        Row(Modifier.fillMaxWidth().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Bottom + WindowInsetsSides.Horizontal)).padding(horizontal = 4.dp), Arrangement.SpaceEvenly, Alignment.CenterVertically) {
            IconButton({ core.turn(list[n - 1]) }, enabled = n > 0) { Icon(Icons.AutoMirrored.Filled.NavigateBefore, "Vorige Seite") }
            Text("${n + 1} / ${list.size}")
            IconButton({ core.turn(list[n + 1]) }, enabled = n >= 0 && n < list.size - 1) { Icon(Icons.AutoMirrored.Filled.NavigateNext, "Nächste Seite") }
            Choice(Icons.Default.PanTool, "Ansehen", editor.tool == Tool.Hand && !laser) { take(Tool.Hand) }
            Choice(Icons.Default.Adjust, "Laserpointer", laser) { take(Tool.Hand, true) }
            Choice(Icons.Default.Draw, "Stift", editor.tool == Tool.Pen && !laser) { take(Tool.Pen) }
            IconButton(dark) { Icon(Icons.Default.BrightnessLow, "Bild schwarz") }
            IconButton({ core.showing = false }) { Icon(Icons.Default.Close, "Präsentation beenden") }
        }
    }
}
/** Without "onFile" only pictures can be inserted, as on course pages. */
@Composable
fun Tools(editor: Editor, onPhoto: () -> Unit, onPicture: () -> Unit, onFile: (() -> Unit)? = null, onTerm: () -> Unit = {}, onLink: () -> Unit = {}, onTable: () -> Unit = {}, onRecord: () -> Unit = {}, onPaste: () -> Unit = {}) {
    var add by remember { mutableStateOf(false) }
    var free by remember { mutableStateOf(false) }
    val pen = editor.pen
    Surface(color = MaterialTheme.colorScheme.surfaceContainer, shadowElevation = 6.dp) {
        Column(Modifier.windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Bottom + WindowInsetsSides.Horizontal))) {
            val row = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 6.dp)
            when (editor.tool) {
                Tool.Pen -> {
                    Row(row, verticalAlignment = Alignment.CenterVertically) {
                        for (p in editor.pens) Choice(penIcons.getValue(p.name), p.name, pen === p, Color(rgb(p.color))) { editor.pen = p }
                        VerticalDivider(Modifier.height(28.dp).padding(horizontal = 4.dp))
                        for ((i, w) in pen.sizes.withIndex()) Box(Modifier.size(44.dp).clip(CircleShape).background(if (pen.width == w) MaterialTheme.colorScheme.secondaryContainer else Color.Transparent).clickable { pen.width = w }.semantics { contentDescription = "Strich " + listOf("fein", "mittel", "breit")[i]; selected = pen.width == w }, Alignment.Center) { Box(Modifier.size(20.dp, (2 + 3 * i).dp).background(LocalContentColor.current, CircleShape)) }
                    }
                    Row(row, verticalAlignment = Alignment.CenterVertically) { for (c in if (pen.kind == "Textmarker") markColors else inkColors) Dot(c, pen.color == c) { pen.color = c }; IconButton({ free = true }) { Icon(Icons.Default.Colorize, "Eigene Farbe") } }
                }
                Tool.Shape -> Row(row) { for (s in shapeKinds) FilterChip(editor.shape == s, { editor.shape = s }, { Text(s) }, Modifier.padding(horizontal = 3.dp)) }
                Tool.Eraser -> Row(row) { FilterChip(!editor.wholeStrokes, { editor.wholeStrokes = false }, { Text("Teile von Strichen") }, Modifier.padding(horizontal = 3.dp)); FilterChip(editor.wholeStrokes, { editor.wholeStrokes = true }, { Text("Ganze Striche") }, Modifier.padding(horizontal = 3.dp)) }
                else -> {}
            }
            if (editor.penOnly && editor.tool in setOf(Tool.Pen, Tool.Eraser)) Row(row, verticalAlignment = Alignment.CenterVertically) { FilterChip(false, { editor.penOnly = false }, { Text("Auch mit dem Finger schreiben") }, leadingIcon = { Icon(Icons.Default.TouchApp, null, Modifier.size(18.dp)) }) }
            Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp, vertical = 2.dp), Arrangement.SpaceEvenly, Alignment.CenterVertically) {
                val icons = mapOf(Tool.Hand to Icons.Default.PanTool, Tool.Pen to penIcons.getValue(pen.name), Tool.Eraser to eraser, Tool.Select to Icons.Default.HighlightAlt, Tool.Text to Icons.Default.TextFields, Tool.Shape to Icons.Default.Category)
                for (t in Tool.entries) Choice(icons.getValue(t), t.label, editor.tool == t, if (t == Tool.Pen) Color(rgb(pen.color)) else null) { editor.tool = t; if (t != Tool.Select) { editor.selection = emptySet(); editor.refresh() } }
                Box {
                    IconButton({ add = true }) { Icon(Icons.Default.AddCircleOutline, "Einfügen") }
                    DropdownMenu(add, { add = false }) {
                        val on = editor.page.readOnly == null
                        for ((text, icon, run) in listOf(Triple("Aus Zwischenablage", Icons.Default.ContentPaste, onPaste), Triple("Foto aufnehmen", Icons.Default.PhotoCamera, onPhoto), Triple("Bild", Icons.Default.Image, onPicture)) + if (onFile == null) emptyList() else listOf(Triple("Ton aufnehmen", Icons.Default.Mic, onRecord), Triple("PDF oder Datei", Icons.Default.AttachFile, onFile), Triple("Tabelle", Icons.Default.TableChart, onTable), Triple("Formel", Icons.Default.Functions, onTerm), Triple("Link", Icons.Default.Link, onLink)))
                            DropdownMenuItem({ Text(text) }, { add = false; run() }, enabled = on, leadingIcon = { Icon(icon, null) })
                    }
                }
            }
        }
    }
    if (free) ColorDialog(pen.color, { free = false }) { pen.color = it }
}
@Composable
private fun Dot(c: String, on: Boolean, run: () -> Unit) = Box(Modifier.size(44.dp).clip(CircleShape).clickable(onClick = run).semantics { contentDescription = "Farbe $c"; selected = on }, Alignment.Center) {
    Box(Modifier.size(if (on) 34.dp else 26.dp).background(Color(rgb(c)), CircleShape).border(if (on) 3.dp else 1.dp, if (on) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline, CircleShape))
}
@Composable
fun ColorDialog(start: String, close: () -> Unit, done: (String) -> Unit) {
    val hsv = remember { FloatArray(3).also { android.graphics.Color.colorToHSV(rgb(start), it) } }
    var h by remember { mutableFloatStateOf(hsv[0]) }
    var s by remember { mutableFloatStateOf(hsv[1]) }
    var v by remember { mutableFloatStateOf(hsv[2]) }
    val color = android.graphics.Color.HSVToColor(floatArrayOf(h, s, v))
    AlertDialog(close, { TextButton({ close(); done("%06X".format(color and 0xFFFFFF)) }) { Text("Verwenden") } }, dismissButton = { TextButton(close) { Text("Abbrechen") } }, title = { Text("Eigene Farbe") }, text = {
        Column {
            Box(Modifier.fillMaxWidth().height(48.dp).background(Color(color), RoundedCornerShape(10.dp)))
            Text("Farbton", Modifier.padding(top = 10.dp)); Slider(h, { h = it }, valueRange = 0f..359f)
            Text("Sättigung"); Slider(s, { s = it })
            Text("Helligkeit"); Slider(v, { v = it })
        }
    })
}
@Composable
fun SelectionBar(editor: Editor, modifier: Modifier, crop: (Item) -> Unit, stretch: () -> Unit, cards: ((String) -> Unit)? = null, open: (Item) -> Unit) {
    val context = LocalContext.current
    var form by remember { mutableStateOf(false) }
    var colors by remember { mutableStateOf(false) }
    val list = editor.chosen
    Surface(modifier.padding(8.dp), RoundedCornerShape(14.dp), shadowElevation = 6.dp, color = MaterialTheme.colorScheme.surfaceContainerHigh) {
        Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            list.singleOrNull()?.takeIf { it.kind in setOf("Text", "Link", "Datei", "Audio") }?.let { t -> TextButton({ open(t) }) { Text(if (t.kind == "Text") "Bearbeiten" else "Öffnen") } }
            list.singleOrNull()?.takeIf { it.kind == "PDF" && it.isMedia }?.let { t ->
                val n = t.j.optInt("pdfCount")
                IconButton({ editor.change(listOf(t)) { it.edit { put("index", it.index - 1) } } }, enabled = t.index > 1) { Icon(Icons.AutoMirrored.Filled.NavigateBefore, "Vorige PDF-Seite") }
                Text("${t.index} / $n")
                IconButton({ editor.change(listOf(t)) { it.edit { put("index", it.index + 1) } } }, enabled = t.index < n) { Icon(Icons.AutoMirrored.Filled.NavigateNext, "Nächste PDF-Seite") }
            }
            list.singleOrNull()?.takeIf { it.kind == "Bild" }?.let { t -> IconButton({ crop(t) }) { Icon(Icons.Default.Crop, "Zuschneiden") } }
            Box {
                IconButton({ form = true }) { Icon(Icons.Default.AspectRatio, "Strecken und spiegeln") }
                DropdownMenu(form, { form = false }) {
                    @Composable fun line(text: String, run: () -> Unit) = DropdownMenuItem({ Text(text) }, { form = false; run() })
                    if (list.size == 1) line("Strecken oder stauchen", stretch)
                    line("Waagerecht spiegeln") { editor.flip(true) }
                    line("Senkrecht spiegeln") { editor.flip(false) }
                    line("Originalform", editor::straighten)
                }
            }
            IconButton({ editor.remove() }) { Icon(Icons.Default.Delete, "Löschen", tint = MaterialTheme.colorScheme.error) }
            IconButton({ editor.duplicate() }) { Icon(Icons.Default.LibraryAdd, "Duplizieren") }
            val words = list.filter { (it.isText || it.kind == "Tabelle") && it.value.isNotBlank() }
            if (cards != null && words.isNotEmpty()) IconButton({ cards(cardText(words)) }) { Icon(Icons.Default.Style, "Lernkarten daraus") }
            IconButton({ editor.copy(context) }) { Icon(Icons.Default.ContentCopy, "Kopieren") }
            IconButton({ editor.copy(context, true) }) { Icon(Icons.Default.ContentCut, "Ausschneiden") }
            IconButton({ colors = true }) { Icon(Icons.Default.Palette, "Farbe") }
            IconButton({ editor.front(true) }) { Icon(Icons.Default.FlipToFront, "Nach vorn") }
            IconButton({ editor.front(false) }) { Icon(Icons.Default.FlipToBack, "Nach hinten") }
            IconButton({ editor.lock() }) { Icon(Icons.Default.Lock, "Sperren") }
            IconButton({ editor.hide() }) { Icon(if (list.all { it.hidden }) Icons.Default.Visibility else Icons.Default.VisibilityOff, if (list.all { it.hidden }) "Nicht mehr privat" else "Privat · fehlt in PDF und Präsentation") }
        }
    }
    if (colors) AlertDialog({ colors = false }, { TextButton({ colors = false }) { Text("Fertig") } }, title = { Text("Farbe") }, text = { Swatches((inkColors + markColors), list.firstOrNull()?.ink?.color ?: "") { colors = false; editor.color(it) } })
}
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PaperDialog(editor: Editor, close: () -> Unit, changed: () -> Unit) = AlertDialog(close, { TextButton(close) { Text("Fertig") } }, title = { Text("Papier und Raster") }, text = {
    var refused by remember { mutableStateOf(false) }
    Column {
        editor.tick
        Text("Papier", style = MaterialTheme.typography.labelLarge)
        FlowRow { for (p in listOf("Endlos", "A4 Hoch", "A4 Quer")) FilterChip(editor.page.paper == p, { val next = editor.page.setPaper(p); refused = next == null; if (next != null) { editor.edit { next }; changed() } }, { Text(p) }, Modifier.padding(end = 6.dp)) }
        if (refused) Text("Nicht gewechselt: Nicht alles passt dort auf die Blätter. Verschiebe den Inhalt zuerst oder wähle ein anderes Format.", color = MaterialTheme.colorScheme.error)
        Text("Raster", Modifier.padding(top = 10.dp), style = MaterialTheme.typography.labelLarge)
        FlowRow { for (g in listOf("Punkte", "Karos", "Linien", "Blanko")) FilterChip(editor.page.grid == g, { editor.edit { it.edit { put("grid", g) } } }, { Text(g) }, Modifier.padding(end = 6.dp)) }
    }
})

// MARK: Writing text

/** Puts the look of the runs onto the letters of the field. */
private fun styled(runs: List<Run>, dark: Boolean) = AnnotatedString.Builder().apply {
    for (r in runs) {
        // Black ink is hard to read on a dark dialog. The sheet itself stays white.
        val c = if (dark && r.color == "000000") Color.White else Color(rgb(r.color))
        pushStyle(SpanStyle(color = c, fontSize = r.size.coerceIn(8.0, 60.0).sp, fontWeight = if (r.bold) FontWeight.Bold else null, fontStyle = if (r.italic) FontStyle.Italic else null, fontFamily = if (r.face == "Mono" || "Courier" in r.face || r.face == "Menlo") FontFamily.Monospace else if ("Times" in r.face || r.face == "Georgia") FontFamily.Serif else null,
            textDecoration = listOfNotNull(TextDecoration.Underline.takeIf { r.underline }, TextDecoration.LineThrough.takeIf { r.strike }).let { if (it.isEmpty()) null else TextDecoration.combine(it) }, background = r.back?.let { Color(rgb(it)) } ?: Color.Unspecified))
        append(r.text)
        pop()
    }
}.toAnnotatedString()

/** Splits the runs so that a part can be changed. */
fun changed(runs: List<Run>, from: Int, to: Int, f: (Run) -> Run): List<Run> {
    var at = 0
    return joined(runs.flatMap { r ->
        val a = (from - at).coerceIn(0, r.text.length)
        val b = (to - at).coerceIn(a, r.text.length)
        at += r.text.length
        listOf(r.copy(text = r.text.take(a)), f(r.copy(text = r.text.substring(a, b))), r.copy(text = r.text.drop(b)))
    })
}
/** The runs after typing. New letters look like the one before them. */
fun typed(runs: List<Run>, base: Run, next: String): List<Run> {
    val old = runs.joinToString("") { it.text }
    if (old == next) return runs
    val a = old.commonPrefixWith(next).length
    val b = old.drop(a).commonSuffixWith(next.drop(a)).length
    val put = next.substring(a, next.length - b)
    var at = 0
    var look = runs.firstOrNull() ?: base
    for (r in runs) { if (at < a) look = r; at += r.text.length }
    val head = changed(runs, a, old.length) { it.copy(text = "") }
    val tail = changed(runs, 0, old.length - b) { it.copy(text = "") }
    return joined(head + look.copy(text = put) + tail)
}
@Composable
fun WordsEditor(t: Item, close: () -> Unit, save: (List<Run>) -> Boolean) {
    val base = remember { Texts.plain(t).copy(text = "") }
    val dark = androidx.compose.foundation.isSystemInDarkTheme()
    var runs by remember { mutableStateOf(joined(Texts.runs(t))) }
    var next by remember { mutableStateOf(base) } // For a text that is still empty.
    var field by remember { mutableStateOf(styled(runs, dark).let { TextFieldValue(it, TextRange(it.length)) }) }
    var trouble by remember { mutableStateOf("") }
    val title = t.role == "title"
    val lossy = remember { runs.any { it.lossy } }
    val focus = remember { FocusRequester() }
    fun look(f: (Run) -> Run) {
        val s = field.selection
        if (runs.isEmpty()) next = f(next) else runs = if (s.collapsed) runs.map(f) else changed(runs, s.min, s.max, f)
        field = field.copy(annotatedString = styled(runs, dark))
    }
    val first = field.selection.let { s -> var at = 0; runs.firstOrNull { at += it.text.length; at > s.min } ?: runs.lastOrNull() ?: next }
    Dialog(close, DialogProperties(usePlatformDefaultWidth = false)) {
        // Inside the dialog, so that its window and the field are there first.
        val keys = androidx.compose.ui.platform.LocalSoftwareKeyboardController.current
        val ready = androidx.compose.ui.platform.LocalWindowInfo.current.isWindowFocused
        LaunchedEffect(ready) { if (ready && !lossy) { runCatching { focus.requestFocus() }; keys?.show() } }
        Surface(Modifier.fillMaxSize()) {
            Column(Modifier.fillMaxSize().safeDrawingPadding().imePadding()) {
                Row(Modifier.fillMaxWidth().padding(4.dp), verticalAlignment = Alignment.CenterVertically) {
                    IconButton(close) { Icon(Icons.Default.Close, "Verwerfen") }
                    Text(if (title) "Titel" else "Text", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                    Button({ if (lossy) close() else if (save(runs)) close() else trouble = "Text nicht gesichert. Er wurde inzwischen an einem anderen Gerät geändert oder gelöscht, oder seine Formatierung wird hier nicht unterstützt. Bitte kopiere deine Eingabe." }) { Text(if (lossy) "Schließen" else "Fertig") }
                }
                if (lossy) Text("Dieser Text enthält Formatierungen vom Mac, die hier verloren gingen. Er lässt sich deshalb nur ansehen.", Modifier.padding(16.dp, 4.dp), color = MaterialTheme.colorScheme.error)
                if (trouble.isNotEmpty()) Text(trouble, Modifier.padding(16.dp, 4.dp), color = MaterialTheme.colorScheme.error)
                BasicTextField(field, { v ->
                    if (v.text != field.text) runs = typed(runs, next, v.text).ifEmpty { emptyList() }
                    field = v.copy(annotatedString = styled(runs, dark))
                }, Modifier.weight(1f).fillMaxWidth().padding(18.dp).focusRequester(focus), readOnly = lossy, singleLine = title, textStyle = TextStyle(fontSize = 18.sp, color = LocalContentColor.current), cursorBrush = SolidColor(MaterialTheme.colorScheme.primary), keyboardOptions = KeyboardOptions(KeyboardCapitalization.Sentences),
                    decorationBox = { inner -> Box { if (field.text.isEmpty()) Text("Hier schreiben", color = MaterialTheme.colorScheme.onSurfaceVariant); inner() } })
                if (!title && !lossy) Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceContainer).horizontalScroll(rememberScrollState()).padding(horizontal = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Choice(Icons.Default.FormatBold, "Fett", first.bold) { val on = !first.bold; look { it.copy(bold = on) } }
                    Choice(Icons.Default.FormatItalic, "Kursiv", first.italic) { val on = !first.italic; look { it.copy(italic = on) } }
                    Choice(Icons.Default.FormatUnderlined, "Unterstrichen", first.underline) { val on = !first.underline; look { it.copy(underline = on) } }
                    IconButton({ look { it.copy(size = (it.size - 2).coerceAtLeast(6.0)) } }) { Icon(Icons.Default.TextDecrease, "Kleiner") }
                    Text("%.0f".format(first.size))
                    IconButton({ look { it.copy(size = (it.size + 2).coerceAtMost(200.0)) } }) { Icon(Icons.Default.TextIncrease, "Größer") }
                    for (c in inkColors.take(6)) Dot(c, first.color == c) { look { it.copy(color = c) } }
                }
            }
        }
    }
}
@Composable
private fun TermEditor(t: Item?, close: () -> Unit, save: (String, Double) -> Boolean) {
    var failed by remember { mutableStateOf(false) }
    var text by rememberSaveable { mutableStateOf(t?.value ?: "") }
    val size = t?.ink?.width ?: 22.0
    val result = remember(text) { runCatching { Formula.set(text, 40.0) } }
    AlertDialog(close, { TextButton({ if (save(text, size)) close() else failed = true }, enabled = result.isSuccess) { Text("Einfügen") } }, dismissButton = { TextButton(close) { Text("Abbrechen") } }, title = { Text("Formel") }, text = {
        Column {
            Box(Modifier.fillMaxWidth().height(120.dp).background(Color.White, RoundedCornerShape(8.dp)), Alignment.Center) {
                val f = result.getOrNull()
                if (f != null) androidx.compose.foundation.Canvas(Modifier.fillMaxSize().padding(8.dp)) {
                    drawContext.canvas.nativeCanvas.let { c ->
                        val k = minOf(1.6, this.size.width / f.width, this.size.height / f.height)
                        c.save(); c.translate(((this.size.width - f.width * k) / 2).toFloat(), ((this.size.height - f.height * k) / 2).toFloat()); c.scale(k.toFloat(), k.toFloat())
                        f.draw(c, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG), 0.0, 0.0)
                        c.restore()
                    }
                } else Text(result.exceptionOrNull()?.message ?: "", color = Color(0xFF5F6875), modifier = Modifier.padding(8.dp))
            }
            if (failed) Text("Formel nicht gesichert. Bitte kopiere deine Eingabe.", color = MaterialTheme.colorScheme.error)
            OutlinedTextField(text, { text = it }, Modifier.fillMaxWidth().padding(top = 10.dp), minLines = 2, supportingText = { Text("Zum Beispiel: c = n over V oder x^2 + sqrt{y}") }, keyboardOptions = KeyboardOptions(KeyboardCapitalization.None, false))
        }
    })
}
