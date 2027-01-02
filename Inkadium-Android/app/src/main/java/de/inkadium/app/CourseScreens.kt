package de.inkadium.app

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.*
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject

private val states = mapOf("open" to "Offen", "submitted" to "Abgegeben", "returned" to "Zu überarbeiten", "reviewed" to "Korrigiert")
private fun day(s: Long): String = java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.MEDIUM, java.text.DateFormat.SHORT, java.util.Locale.GERMANY).format(s * 1000)
private fun said(e: Throwable) = if (e is java.io.IOException && e !is ServerError) "Keine Verbindung. Kurse brauchen Internet." else e.message ?: "Das hat nicht geklappt."

/** Loads something from the server and shows what went wrong. */
@Composable
private fun <T> Loaded(key: Any?, load: () -> T, content: @Composable (T) -> Unit) {
    var again by remember { mutableIntStateOf(0) }
    val r by produceState<Result<T>?>(null, key, again) { value = withContext(Dispatchers.IO) { runCatching(load) } }
    r.let { x ->
        if (x == null) Box(Modifier.fillMaxSize(), Alignment.Center) { CircularProgressIndicator() }
        else if (x.isSuccess) content(x.getOrThrow())
        else Column(Modifier.fillMaxSize().padding(32.dp), Arrangement.Center, Alignment.CenterHorizontally) { Text(said(x.exceptionOrNull()!!)); OutlinedButton({ again++ }, Modifier.padding(top = 16.dp)) { Text("Erneut versuchen") } }
    }
}

@Composable
fun CoursesScreen(core: Core, bar: SnackbarHostState) = Scaffold(topBar = { Bar(core, "Kurse") }, snackbarHost = { SnackbarHost(bar) }) { inside ->
    Box(Modifier.fillMaxSize().padding(inside)) { Loaded(Unit, core.courses::list) { list ->
        LazyColumn(Modifier.fillMaxSize()) {
            if (list.isEmpty()) item { Text("Noch kein Kurs. " + if (core.courses.staff) "Kurse und Klassen legst du am Mac, am iPad oder im Browser an." else "Deine Lehrkraft fügt dich hinzu.", Modifier.padding(24.dp)) }
            items(list, { it.getString("id") }) { c -> ListItem({ Text(c.getString("title")) }, Modifier.clickable { core.go(Place.Course(c.getString("id"))) }, leadingContent = { Icon(Icons.Default.School, null) }, trailingContent = { c.optInt("waiting").takeIf { it > 0 }?.let { Badge { Text("$it " + if (core.courses.staff) "zu korrigieren" else "zu erledigen", Modifier.padding(4.dp)) } } }) }
        }
    } }
}

private class Line(val id: String, val title: String, val depth: Int, val node: JSONObject?)
/** The nodes of one area in their order, containers before their contents. */
private fun lines(nodes: List<JSONObject>, area: String, owner: String?): List<Line> {
    val inside = nodes.filter { it.text("area") == area && it.text("owner") == owner }.groupBy { it.text("parent") }
    fun walk(p: String?, d: Int): List<Line> = inside[p].orEmpty().flatMap { n -> listOf(Line(n.getString("id"), n.getString("title"), d, n)) + walk(n.getString("id"), d + 1) }
    return walk(null, 0)
}
@Composable
fun CourseScreen(core: Core, bar: SnackbarHostState, id: String) {
    var round by remember { mutableIntStateOf(0) }
    var naming by remember { mutableStateOf(false) }
    var giving by remember { mutableStateOf<String?>(null) }
    val open = core.folded
    val scope = rememberCoroutineScope()
    var title by remember { mutableStateOf("Kurs") }
    val staff = core.courses.staff
    Scaffold(topBar = { Bar(core, title) { IconButton({ round++ }) { Icon(Icons.Default.Refresh, "Aktualisieren") } } }, snackbarHost = { SnackbarHost(bar) },
        floatingActionButton = { if (!staff) ExtendedFloatingActionButton({ Text("Neue Seite") }, { Icon(Icons.Default.Add, "Neue Seite") }, { naming = true }) }) { inside ->
        Box(Modifier.fillMaxSize().padding(inside)) { Loaded(round, { core.courses.course(id) }) { d ->
            LaunchedEffect(d) { title = d.getJSONObject("course").getString("title") }
            val nodes = d.getJSONArray("nodes").objects()
            val people = d.getJSONArray("members").objects().filter { it.text("role") == "student" }
            val names = people.associate { it.getString("id") to it.getString("name") }
            val now = System.currentTimeMillis() / 1000
            val tasks = nodes.filter { it.text("kind") == "page" && it.text("area") == "student" && if (staff) it.text("state") == "submitted" && it.text("owner") in names else it.optBoolean("fixed") || !it.isNull("due") }
                .sortedWith(compareBy({ !staff && it.text("state") !in setOf("open", "returned") }, { if (it.isNull("due")) Long.MAX_VALUE else it.getLong("due") }))
            val parts = listOf(Triple("library", "Inhaltsbibliothek", lines(nodes, "library", null))) + if (staff) listOf(Triple("prep", "Vorbereitung", lines(nodes, "prep", null))) + people.map { p -> Triple(p.getString("id"), "Heft von " + p.getString("name"), lines(nodes, "student", p.getString("id"))) } else listOf(Triple("mein", "Mein Heft", lines(nodes, "student", core.courses.me)))
            LazyColumn(Modifier.fillMaxSize(), core.roll("k$id"), contentPadding = PaddingValues(bottom = 96.dp)) {
                item { Text(if (staff) "Zu korrigieren" else "Meine Aufgaben", Modifier.padding(16.dp, 10.dp), style = MaterialTheme.typography.titleMedium) }
                if (tasks.isEmpty()) item { Text(if (staff) "Gerade liegt keine Abgabe vor." else "Gerade ist nichts zu tun.", Modifier.padding(16.dp, 4.dp), color = MaterialTheme.colorScheme.onSurfaceVariant) }
                items(tasks, { "a" + it.getString("id") }) { n ->
                    val late = !n.isNull("due") && n.getLong("due") < now && n.text("state") in setOf("open", "returned")
                    ListItem({ Text(n.getString("title"), fontWeight = if (n.optBoolean("fresh")) FontWeight.Bold else null) }, Modifier.clickable { core.go(Place.Work(id, n.getString("id"))) }, overlineContent = names[n.text("owner")]?.let { { Text(it) } },
                        supportingContent = { Text(listOfNotNull(states[n.text("state")], if (n.isNull("due")) null else "Frist " + day(n.getLong("due")), if (late) "überfällig" else null).joinToString(" · "), color = if (late) MaterialTheme.colorScheme.error else Color.Unspecified) }, leadingContent = { Icon(Icons.AutoMirrored.Filled.Assignment, null) })
                }
                for ((key, name, list) in parts) {
                    item("t$key") {
                        HorizontalDivider()
                        Row(Modifier.fillMaxWidth().clickable { core.fold("$id/$key") }.padding(16.dp, 14.dp), verticalAlignment = Alignment.CenterVertically) { Icon(if (open["$id/$key"] == true) Icons.Default.ExpandMore else Icons.Default.ChevronRight, if (open["$id/$key"] == true) "Aufgeklappt" else "Zugeklappt"); Text(name, Modifier.weight(1f).padding(start = 8.dp), style = MaterialTheme.typography.titleMedium); Text("${list.count { it.node?.text("kind") == "page" }}") }
                    }
                    if (open["$id/$key"] == true) items(list, { key + it.id }) { l ->
                        val page = l.node?.text("kind") == "page"
                        Row(Modifier.fillMaxWidth().clickable(page) { core.go(Place.Work(id, l.id)) }.padding(start = (28 + 16 * l.depth.coerceAtMost(6)).dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(if (page) Icons.Default.Description else Icons.Default.Folder, null, tint = MaterialTheme.colorScheme.primary)
                            Text(l.title, Modifier.weight(1f).padding(12.dp, 14.dp), fontWeight = if (page) null else FontWeight.SemiBold)
                            states[l.node?.text("state")]?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                            if (staff && l.node?.text("area") != "student" && page) IconButton({ giving = l.id }) { Icon(Icons.AutoMirrored.Filled.Send, "${l.title} verteilen") } else Spacer(Modifier.width(12.dp))
                        }
                    }
                }
            }
            giving?.let { g -> Recipients(core, d, { giving = null }) { all, groups, users, due -> giving = null; scope.launch { runCatching { withContext(Dispatchers.IO) { core.courses.distribute(g, all, groups, users, due, false) } }.onSuccess { core.say(given(it)); round++ }.onFailure { core.say(said(it)) } } } }
        } }
    }
    if (naming) Ask("Neue Seite in deinem Heft", action = "Anlegen", close = { naming = false }) { name -> scope.launch { runCatching { withContext(Dispatchers.IO) { core.courses.newPage(id, name) } }.onSuccess { core.go(Place.Work(id, it)) }.onFailure { core.say(said(it)) } } }
}
private fun given(r: JSONObject) = r.getInt("count").let { if (it == 0) "Alle haben diese Seite schon." else if (it == 1) "Eine Kopie verteilt." else "$it Kopien verteilt." }

/** Whom a page goes to, and until when it is due. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Recipients(core: Core, d: JSONObject, close: () -> Unit, done: (Boolean, List<String>, List<String>, Long?) -> Unit) {
    val people = d.getJSONArray("members").objects().filter { it.text("role") == "student" && it.optInt("disabled") == 0 && !it.optBoolean("disabled") }
    val groups = d.getJSONArray("groups").objects()
    var all by remember { mutableStateOf(false) }
    val on = remember { mutableStateMapOf<String, Boolean>() }
    var due by remember { mutableStateOf<Long?>(null) }
    var dating by remember { mutableStateOf(false) }
    if (dating) {
        val s = rememberDatePickerState()
        DatePickerDialog({ dating = false }, { TextButton({
            // The end of that day, in the time zone of this device.
            s.selectedDateMillis?.let { m -> due = java.time.Instant.ofEpochMilli(m).atZone(java.time.ZoneOffset.UTC).toLocalDate().atTime(23, 59).atZone(java.time.ZoneId.systemDefault()).toEpochSecond() }
            dating = false
        }) { Text("Übernehmen") } }, dismissButton = { TextButton({ due = null; dating = false }) { Text("Ohne Frist") } }) { DatePicker(s) }
        return
    }
    @Composable fun line(text: String, checked: Boolean, set: (Boolean) -> Unit) = Row(Modifier.fillMaxWidth().clickable { set(!checked) }, verticalAlignment = Alignment.CenterVertically) { Checkbox(checked, set); Text(text) }
    val some = on.any { it.value }
    AlertDialog(close, { TextButton({ done(all, groups.map { it.getString("id") }.filter { on[it] == true }, people.map { it.getString("id") }.filter { on[it] == true }, due) }, enabled = people.isNotEmpty() && (all || some)) { Text("Verteilen") } }, dismissButton = { TextButton(close) { Text("Abbrechen") } }, title = { Text("Verteilen an") }, text = {
        Column(Modifier.verticalScroll(rememberScrollState())) {
            if (people.isEmpty()) Text("Der Kurs hat noch keine Lernenden.")
            TextButton({ dating = true }) { Icon(Icons.Default.Event, null); Text(due?.let { " Frist " + day(it) } ?: " Frist festlegen") }
            line("Alle im Kurs", all) { all = it }
            if (!all) { for (g in groups) line(g.getString("title") + " (Gruppe)", on[g.getString("id")] == true) { on[g.getString("id")] = it }; for (p in people) line(p.getString("name"), on[p.getString("id")] == true) { on[p.getString("id")] = it } }
            Text("Vorhandene Kopien bleiben unverändert.", color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
        }
    })
}
/** From a page of the own notebook to the class. */
@Composable
fun HandOutDialog(core: Core, page: String, close: () -> Unit) {
    var course by remember { mutableStateOf<JSONObject?>(null) }
    var trouble by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(true) }
    var list by remember { mutableStateOf(emptyList<JSONObject>()) }
    // The template stays the same when a second attempt is needed.
    var made by remember { mutableStateOf<Pair<String, String>?>(null) }
    val scope = rememberCoroutineScope()
    fun <T> load(work: () -> T, then: (T) -> Unit) { busy = true; scope.launch { runCatching { withContext(Dispatchers.IO) { work() } }.onSuccess(then).onFailure { trouble = said(it) }; busy = false } }
    LaunchedEffect(Unit) { load(core.courses::list) { list = it } }
    val c = course
    if (c != null && !busy && trouble.isEmpty()) return Recipients(core, c, close) { all, groups, users, due ->
        load({
            val id = c.getJSONObject("course").getString("id")
            val node = made?.takeIf { it.first == id }?.second ?: core.courses.handOut(id, core.store.page(page)!!, Painter(core.media::now)).also { made = id to it }
            core.courses.distribute(node, all, groups, users, due, false)
        }) { core.say(given(it) + " Die Vorlage liegt in der Vorbereitung des Kurses."); close() }
    }
    AlertDialog(close, { TextButton({ if (trouble.isEmpty()) close() else { trouble = ""; if (list.isEmpty()) load(core.courses::list) { list = it } } }) { Text(if (trouble.isEmpty()) "Abbrechen" else "Erneut versuchen") } }, dismissButton = if (trouble.isEmpty()) null else { { TextButton(close) { Text("Abbrechen") } } }, title = { Text("In welchem Kurs?") }, text = {
        Column {
            if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            if (trouble.isNotEmpty()) Text(trouble, color = MaterialTheme.colorScheme.error)
            else if (!busy && list.isEmpty()) Text("Es gibt noch keinen Kurs. Lege ihn am Mac, am iPad oder im Browser an.")
            else for (x in list) ListItem({ Text(x.getString("title")) }, Modifier.clickable(!busy) { load({ core.courses.course(x.getString("id")) }) { course = it } }, colors = ListItemDefaults.colors(containerColor = Color.Transparent))
        }
    })
}

// MARK: One page of a course

@Composable
fun WorkScreen(core: Core, bar: SnackbarHostState, course: String, id: String) {
    var round by remember { mutableIntStateOf(0) }
    var choice by remember { mutableStateOf<Work?>(null) }
    var asked by remember { mutableStateOf<Work?>(null) }
    class Ready(val work: Work, val below: List<Item>, val pictures: Map<String, android.graphics.Bitmap>)
    fun ready(w: Work): Ready { val p = HashMap<String, android.graphics.Bitmap>(); return Ready(w, core.courses.below(w.base) { n, b -> p[n] = b }, p) }
    var current by remember { mutableStateOf<Ready?>(null) }
    var trouble by remember { mutableStateOf("") }
    LaunchedEffect(round) {
        trouble = ""
        current = null
        runCatching { withContext(Dispatchers.IO) { core.courses.open(id).let { o -> Triple(ready(o.work), o.other, o.damaged) } } }.onSuccess { (r, other, damaged) ->
            if (damaged) core.say("Die gespeicherte Arbeit auf diesem Gerät war unlesbar. Sie wurde beiseitegelegt, hier steht der Stand vom Server.")
            core.media.pinned.clear()
            core.media.pinned.putAll(r.pictures)
            asked = other
            choice = r.work
            current = r
            launch(Dispatchers.IO) { runCatching { core.courses.seen(listOf(id)) } }
        }.onFailure { trouble = said(it) }
    }
    DisposableEffect(Unit) { onDispose { core.media.pinned.clear() } }
    val r = current
    if (r == null) Scaffold(topBar = { Bar(core, "Kursseite") }, snackbarHost = { SnackbarHost(bar) }) { inside ->
        Column(Modifier.fillMaxSize().padding(inside).padding(32.dp), Arrangement.Center, Alignment.CenterHorizontally) { if (trouble.isEmpty()) CircularProgressIndicator() else { Text(trouble); OutlinedButton({ round++ }, Modifier.padding(top = 16.dp)) { Text("Erneut versuchen") } } }
    }
    else if (asked != null) AlertDialog({}, title = { Text("Ungesendete Arbeit") }, text = { Text("Auf dem Server liegt ein neuerer Stand dieser Seite. Auf diesem Gerät gibt es Striche, die noch nicht gesendet wurden. Sollen sie auf den neuen Stand gelegt werden?") },
        confirmButton = { TextButton({
            val o = asked!!
            val known = r.work.items.map { it.j.with { remove("id") } }
            // What is on the server already is not added twice.
            val more = o.items.filter { t -> known.none { same(it, t.j.with { remove("id") }) } }
            val w = Work(r.work.base, r.work.items + more, r.work.answers.mapIndexed { i, a -> o.answers.getOrNull(i)?.takeIf { it.isNotBlank() } ?: a }, r.work.mark, true)
            core.attempt { core.courses.keep(id, w); current = Ready(w, r.below, r.pictures); asked = null }
        }, enabled = core.courses.editable(r.work.base)) { Text("Übernehmen") } }, dismissButton = { TextButton({ core.courses.forget(id); asked = null }) { Text("Verwerfen") } })
    else key(r) { WorkSheet(core, bar, r.work, r.below) { round++ } }
}
@Composable
private fun WorkSheet(core: Core, bar: SnackbarHostState, start: Work, below: List<Item>, reload: () -> Unit) {
    val courses = core.courses
    var work by remember { mutableStateOf(start) }
    val d = work.base
    val info = d.getJSONObject("page")
    val id = info.getString("id")
    val edit = courses.editable(d)
    val correcting = edit && courses.staff
    val live = remember { Live(id, courses.page(start.base, below, start.items)) }
    val editor = remember { Editor(core.store, live, say = core::say).also { e -> if (correcting) { e.pens.take(2).forEach { it.color = "C8102E" }; e.tool = Tool.Pen } } }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val sheet = remember { SheetView(context, editor, core.media, HashMap()) }
    val answers = remember { mutableStateListOf<String>().apply { addAll(start.answers) } }
    var words by remember { mutableStateOf<Pair<Item, Boolean>?>(null) }
    var crop by remember { mutableStateOf<Item?>(null) }
    var stretch by remember { mutableStateOf(false) }
    var texts by remember { mutableStateOf(false) }
    var ending by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    val fixed = remember { below.map { it.id }.toSet() }
    fun own() = live.page.items.filter { it.id !in fixed }
    var last by remember { mutableStateOf(start.items to start.answers) }
    fun keep() {
        val (o, a) = own() to answers.toList()
        if (!courses.editable(work.base) || o.size == last.first.size && o.indices.all { o[it] === last.first[it] } && a == last.second) return
        work = Work(work.base, o, a, work.mark, true)
        courses.keep(id, work)
        last = o to a
    }
    LaunchedEffect(editor.tick, answers.toList()) { delay(700); core.attempt(::keep) }
    DisposableEffect(Unit) { val f = { keep() }; core.leaving = f; onDispose { runCatching(f); core.leaving = null } }
    fun send(submit: Boolean, then: (Work) -> Unit = {}) {
        if (busy) return
        busy = true
        scope.launch {
            runCatching {
                keep()
                val (o, a, w) = Triple(own(), answers.toList(), work)
                withContext(Dispatchers.IO) { courses.send(w.base, below, o, a, Painter(core.media::now), submit) }.also { last = o to a; work = it }
            }.onSuccess { busy = false; then(it) }.onFailure { busy = false; if ((it as? ServerError)?.status == 409) { core.say(it.message ?: ""); reload() } else core.say(if (it is ServerError) it.message!! else "Nicht gesendet. Die Arbeit liegt auf diesem Gerät. " + said(it)) }
        }
    }
    sheet.open = { t, _ -> if (edit && t.isText && !t.locked) words = t to false }
    sheet.newText = { at -> if (edit) words = textItem(at) to true }
    LaunchedEffect(Unit) { if (!edit) editor.tool = Tool.Hand }
    fun picture(uri: android.net.Uri) = scope.launch {
        runCatching { withContext(Dispatchers.IO) { core.output.image(uri) } }.onSuccess { (asset, w, h) -> editor.add(listOf(Item.make("Bild", around(sheet.spot(), w.toDouble(), h.toDouble(), Pt(400.0, 480.0))) { put("asset", asset) }), true) }.onFailure { core.say("Dieses Bild lässt sich nicht lesen.") }
    }
    val photo = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { if (it) picture(core.output.camera(false).second) }
    val images = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(10)) { l -> l.forEach { picture(it) } }
    Scaffold(
        snackbarHost = { SnackbarHost(bar) },
        topBar = {
            Surface(color = MaterialTheme.colorScheme.surfaceContainer) {
                Row(Modifier.fillMaxWidth().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal)).height(52.dp), verticalAlignment = Alignment.CenterVertically) {
                    IconButton(core::back) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Zurück") }
                    Column(Modifier.weight(1f)) {
                        Text(info.text("title") ?: "", maxLines = 1, overflow = TextOverflow.Ellipsis, fontWeight = FontWeight.SemiBold)
                        Text(listOfNotNull(d.text("name")?.ifEmpty { null }, states[info.text("state")], if (work.dirty) "noch nicht gesendet" else null).joinToString(" · "), maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
                    }
                    if (edit) { editor.tick; IconButton({ editor.undo() }, enabled = editor.canUndo) { Icon(Icons.AutoMirrored.Filled.Undo, "Rückgängig") } }
                    IconButton({ texts = true }) { Icon(Icons.AutoMirrored.Filled.Notes, "Auftrag und Antwort") }
                    if (edit) { IconButton({ send(false) { core.say(if (correcting) "Korrektur gesichert, noch nicht zurückgegeben." else "Gesichert, noch nicht abgegeben.") } }, enabled = !busy) { Icon(Icons.Default.Save, "Sichern") }; TextButton({ ending = true }, enabled = !busy) { Text(if (correcting) "Zurückgeben" else "Abgeben") } }
                    else if (!courses.staff && info.text("owner") == courses.me && info.text("state") == "submitted") TextButton({ busy = true; scope.launch { runCatching { withContext(Dispatchers.IO) { courses.withdraw(d) } }.onSuccess { reload() }.onFailure { core.say(said(it)) }; busy = false } }, enabled = !busy) { Text("Zurückziehen") }
                }
            }
        },
        bottomBar = { if (edit) Tools(editor, onPhoto = { runCatching { photo.launch(core.output.camera(true).second) }.onFailure { core.say("Keine Kamera-App gefunden.") } }, onPicture = { images.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }, onPaste = { editor.paste(context, sheet.spot(), core::say) { picture(it) } }) },
    ) { inside ->
        Box(Modifier.fillMaxSize().padding(inside).clipToBounds()) {
            AndroidView({ sheet }, Modifier.fillMaxSize().semantics { contentDescription = "Kursseite" })
            if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            if (edit && editor.chosen.isNotEmpty()) SelectionBar(editor, Modifier.align(Alignment.TopCenter), { crop = it }, { stretch = true }) { t -> if (t.isText) words = t to false }
        }
    }
    words?.let { (t, fresh) -> WordsEditor(t, { words = null }) { runs -> editor.write(t, runs, fresh) } }
    crop?.let { t -> CropDialog(core, t, { crop = null }) { part -> editor.change(listOf(t)) { it.cropped(part) } } }
    if (stretch) StretchDialog({ stretch = false }, editor::stretch)
    if (texts) AlertDialog({ texts = false }, { TextButton({ texts = false }) { Text("Fertig") } }, title = { Text("Auftrag und Antwort") }, text = {
        Column(Modifier.verticalScroll(rememberScrollState()), Arrangement.spacedBy(12.dp)) {
            d.text("feedback")?.takeIf { it.isNotEmpty() }?.let { Text("Rückmeldung", style = MaterialTheme.typography.labelLarge); Text(it) }
            d.getJSONArray("pages").objects().forEachIndexed { i, p ->
                p.text("body")?.takeIf { it.isNotEmpty() }?.let { Text(it) }
                val own = edit && !courses.staff
                if (own || answers.getOrNull(i)?.isNotEmpty() == true) OutlinedTextField(answers.getOrElse(i) { "" }, { v -> if (i < answers.size) answers[i] = v.take(50000) }, Modifier.fillMaxWidth(), readOnly = !own, label = { Text(if (answers.size > 1) "Antwort zu Blatt ${i + 1}" else "Antwort") }, minLines = 3)
            }
        }
    })
    if (ending && !correcting) Confirm("Jetzt abgeben?", "Danach lässt sich die Seite nicht mehr ändern, bis du die Abgabe zurückziehst oder die Lehrkraft sie zurückgibt.", "Abgeben", { ending = false }) { send(true) { core.say("Abgegeben."); reload() } }
    if (ending && correcting) {
        var text by rememberSaveable { mutableStateOf(d.text("feedback") ?: "") }
        fun give(state: String) { ending = false; send(false) { w -> busy = true; scope.launch { runCatching { withContext(Dispatchers.IO) { courses.review(w.base, state, text) } }.onSuccess { courses.forget(id); core.say("Zurückgegeben."); core.back() }.onFailure { core.say(said(it)) }; busy = false } } }
        AlertDialog({ ending = false }, { TextButton({ give("reviewed") }) { Text("Abschließen") } }, dismissButton = { TextButton({ give("returned") }) { Text("Überarbeiten lassen") } }, title = { Text("Rückmeldung") }, text = { OutlinedTextField(text, { text = it.take(10000) }, Modifier.fillMaxWidth(), minLines = 4, placeholder = { Text("Text für die Schülerin oder den Schüler (optional)") }) })
    }
}
