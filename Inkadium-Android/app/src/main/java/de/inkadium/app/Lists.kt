package de.inkadium.app

import android.graphics.Bitmap
import android.graphics.Canvas
import android.util.LruCache
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.graphics.createBitmap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Bar(core: Core, title: String, back: Boolean = true, actions: @Composable RowScope.() -> Unit = {}) = TopAppBar(
    title = { Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis) }, actions = actions,
    navigationIcon = { if (back) IconButton(core::back) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Zurück") } },
)
@Composable
fun SyncSign(core: Core) {
    val (icon, text) = when (core.state) {
        Sync.State.Local -> Icons.Default.PersonOutline to "Konto · nicht angemeldet"
        Sync.State.Working -> Icons.Default.Sync to "Wird abgeglichen"
        Sync.State.Done -> Icons.Default.CloudDone to "Abgeglichen"
        Sync.State.Waiting -> Icons.Default.CloudOff to "Ohne Verbindung. Alles ist auf diesem Gerät gesichert"
        Sync.State.Problem -> Icons.Default.SyncProblem to core.trouble
    }
    IconButton({ core.go(Place.Account) }) { Icon(icon, text, tint = if (core.state == Sync.State.Problem) MaterialTheme.colorScheme.error else LocalContentColor.current) }
}

/** Asks for one line of text. */
@Composable
fun Ask(title: String, start: String = "", action: String = "Sichern", empty: Boolean = false, lines: Int = 1, more: @Composable () -> Unit = {}, close: () -> Unit, save: (String) -> Boolean = { true }, done: (String) -> Unit = {}) {
    var failed by remember { mutableStateOf(false) }
    var text by rememberSaveable { mutableStateOf(start) }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { kotlinx.coroutines.delay(150); runCatching { focus.requestFocus() } }
    AlertDialog(
        close, title = { Text(title) },
        text = { Column { OutlinedTextField(text, { text = it.take(if (lines > 1) 20000 else 150) }, Modifier.fillMaxWidth().focusRequester(focus), singleLine = lines == 1, minLines = lines, keyboardOptions = KeyboardOptions(KeyboardCapitalization.Sentences)); if (failed) Text("Änderung nicht gesichert. Bitte kopiere deine Eingabe.", color = MaterialTheme.colorScheme.error); more() } },
        confirmButton = { TextButton({ if (save(text.trim())) { close(); done(text.trim()) } else failed = true }, enabled = empty || text.isNotBlank()) { Text(action) } }, dismissButton = { TextButton(close) { Text("Abbrechen") } },
    )
}
@Composable
fun Confirm(title: String, text: String, action: String, close: () -> Unit, done: () -> Unit) = AlertDialog(
    close, title = { Text(title) }, text = { Text(text) },
    confirmButton = { TextButton({ close(); done() }, colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)) { Text(action) } }, dismissButton = { TextButton(close) { Text("Abbrechen") } },
)
/** Runs a change of the store and tells what went wrong. */
fun Core.attempt(work: () -> Unit) { runCatching(work).onFailure { say(it.message ?: "Das hat nicht geklappt.") } }

// MARK: Small pictures

private val pictures = object : LruCache<String, Bitmap>(24 * 1024 * 1024) { override fun sizeOf(k: String, v: Bitmap) = v.byteCount }
@Composable
fun Thumb(core: Core, id: String, modifier: Modifier) {
    val entry = core.store.entry(id)
    var arrived by remember { mutableIntStateOf(0) }
    DisposableEffect(Unit) { val f = { arrived++; Unit }; core.media.listeners += f; onDispose { core.media.listeners -= f } }
    val key = id + System.identityHashCode(entry)
    val picture by produceState(pictures.get(key), key, arrived) {
        if (pictures.get(key) != null) { value = pictures.get(key); return@produceState }
        withContext(Dispatchers.Default) {
            val p = runCatching { core.store.page(id) }.getOrNull() ?: return@withContext
            var complete = true
            val a = p.sheet?.let { p.rect(0) } ?: p.area.let { Box(it.x, it.y, it.w, minOf(it.h, it.w * 1.3)) }
            val b = createBitmap(260, (260 * a.h / a.w).toInt().coerceIn(120, 370))
            val c = Canvas(b).apply { drawColor(-1); scale((260 / a.w).toFloat(), (260 / a.w).toFloat()); translate((-a.x).toFloat(), (-a.y).toFloat()) }
            Painter { n, i -> core.media.get(n, i).also { if (it is Picture.Later) complete = false } }.page(c, p, a, 260 / a.w)
            if (complete) pictures.put(key, b)
            value = b
        }
    }
    Box(modifier.clip(RoundedCornerShape(6.dp)).background(Color.White).border(1.dp, MaterialTheme.colorScheme.outlineVariant, RoundedCornerShape(6.dp))) {
        picture?.let { Image(it.asImageBitmap(), null, Modifier.fillMaxSize(), alignment = Alignment.TopCenter, contentScale = ContentScale.FillWidth) }
    }
}

// MARK: Notebooks

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun LibraryScreen(core: Core, bar: SnackbarHostState) {
    core.tick
    val books = core.store.library()
    var adding by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(core.quick) {
        if (core.quick) core.attempt { core.quick = false; val b = books.firstOrNull(); if (b == null) adding = true else core.store.addPage(b.id, b.id, null).let { core.go(Place.Pages(b.id)); core.write(it) } }
    }
    Scaffold(
        topBar = { Bar(core, "Meine Hefte", false) {
            if (core.api.signedIn) IconButton({ core.go(Place.Courses) }) { Icon(Icons.Default.School, "Kurse") }
            IconButton({ core.go(Place.Search) }) { Icon(Icons.Default.Search, "Suchen") }
            IconButton({ core.go(Place.Archive) }) { Icon(Icons.Default.Archive, "Archiv") }
            SyncSign(core)
        } },
        floatingActionButton = { ExtendedFloatingActionButton({ Text("Neues Heft") }, { Icon(Icons.Default.Add, "Neues Heft") }, { adding = true }) },
        snackbarHost = { SnackbarHost(bar) },
    ) { inside ->
        if (books.isEmpty()) Column(Modifier.fillMaxSize().padding(inside).padding(32.dp), Arrangement.Center, Alignment.CenterHorizontally) {
            Icon(Icons.Default.MenuBook, null, Modifier.size(56.dp), tint = MaterialTheme.colorScheme.primary)
            Text("Noch kein Heft", Modifier.padding(top = 16.dp), style = MaterialTheme.typography.titleLarge)
            Text(if (core.api.signedIn) "Schalte am Mac oder iPad für ein Heft „Abgleichen“ ein oder lege hier eines an." else "Lege ein Heft an. Ein Konto brauchst du nur, um Hefte mit Mac und iPad abzugleichen.", Modifier.padding(top = 8.dp), color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
            if (!core.api.signedIn) OutlinedButton({ core.go(Place.Account) }, Modifier.padding(top = 20.dp)) { Text("Anmelden") }
        }
        else LazyVerticalGrid(GridCells.Adaptive(150.dp), Modifier.fillMaxSize().padding(inside), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
            val recent = core.recent.filter { core.store.entry(it)?.kind == "page" }.take(8)
            if (recent.isNotEmpty()) item("zuletzt", { androidx.compose.foundation.lazy.grid.GridItemSpan(maxLineSpan) }) {
                Column {
                    Text("Zuletzt geöffnet", Modifier.padding(bottom = 8.dp), style = MaterialTheme.typography.titleMedium)
                    Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(12.dp)) {
                        for (p in recent) key(p) { Column(Modifier.width(88.dp).clickable { core.store.entry(p)?.let { core.go(Place.Pages(it.book)); core.go(Place.Sheet(p)) } }) {
                            Thumb(core, p, Modifier.size(88.dp, 104.dp))
                            Text(core.store.title(p).ifEmpty { "Ohne Titel" }, Modifier.padding(top = 4.dp), maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
                        } }
                    }
                }
            }
            items(books, { it.id }) { b -> Cover(core, b) }
        }
    }
    if (adding) {
        var share by rememberSaveable { mutableStateOf(true) }
        Ask("Neues Heft", action = "Anlegen", close = { adding = false }, more = {
            if (core.api.signedIn) Row(Modifier.fillMaxWidth().padding(top = 8.dp).clickable { share = !share }, verticalAlignment = Alignment.CenterVertically) { Checkbox(share, { share = it }); Text("Mit Mac und iPad abgleichen") }
        }) { name ->
            core.attempt { val id = core.store.addBook(name); core.go(Place.Pages(id)); if (core.api.signedIn && share) core.link(id) }
        }
    }
}
fun Core.link(id: String) = sync.run({ sync.share(id) }) { r -> r.onSuccess { sync.soon(0) }.onFailure { say("Das Heft bleibt vorerst nur auf diesem Gerät. ${it.message}") } }

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun Cover(core: Core, b: Book) {
    var menu by remember { mutableStateOf(false) }
    Column(Modifier.combinedClickable(onLongClick = { menu = true }, onLongClickLabel = "Weitere Funktionen") { core.go(Place.Pages(b.id)) }) {
        Box(Modifier.fillMaxWidth().aspectRatio(0.76f).shadow(4.dp, RoundedCornerShape(5.dp, 12.dp, 12.dp, 5.dp)).background(Color(core.store.color(b.id)))) {
            Box(Modifier.fillMaxHeight().width(12.dp).background(Color(0x33000000)))
            Text(core.store.title(b.id), Modifier.padding(start = 26.dp, top = 28.dp, end = 14.dp).fillMaxWidth().background(Color(0xF5FFFCF5), RoundedCornerShape(4.dp)).padding(8.dp, 10.dp), color = Color(0xFF23262B), fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center, maxLines = 4, overflow = TextOverflow.Ellipsis)
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(core.store.tree(b.id).all().size.let { if (it == 1) "1 Seite" else "$it Seiten" }, Modifier.weight(1f), color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
            if (b.born == 0L) Icon(Icons.Default.PhoneAndroid, "Nur auf diesem Gerät", Modifier.size(16.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
            Box { IconButton({ menu = true }) { Icon(Icons.Default.MoreVert, "Weitere Funktionen zu ${core.store.title(b.id)}") }; NodeMenu(core, b.id, b.id, menu) { menu = false } }
        }
    }
}

internal fun Core.deleteBook(id: String) {
    if (!deleting.add(id)) return
    sync.run({ store.remove(id) }) { result ->
        deleting.remove(id)
        result.onSuccess { if (path.last() == Place.Pages(id)) back() }
            .onFailure { say(it.message ?: "Das Heft konnte nicht gelöscht werden.") }
    }
}

/** Everything that can be done with a notebook, folder, section or page in a list. */
@Composable
private fun NodeMenu(core: Core, book: String, id: String, open: Boolean, close: () -> Unit) {
    var dialog by rememberSaveable { mutableStateOf("") }
    val store = core.store
    val e = store.entry(id) ?: return
    val page = e.kind == "page"
    val whole = id == book
    val kind = e.meta.obj("node")?.text("kind")
    @Composable fun line(text: String, icon: androidx.compose.ui.graphics.vector.ImageVector, run: () -> Unit) = DropdownMenuItem({ Text(text) }, { close(); core.attempt(run) }, leadingIcon = { Icon(icon, null) })
    DropdownMenu(open, close) {
        line("Umbenennen", Icons.Default.Edit) { dialog = "name" }
        if (!page) line("Neue Seite", Icons.Default.NoteAdd) { core.write(store.addPage(book, id, null)) }
        if (!page && kind != "Abschnitt") { line("Neuer Abschnitt", Icons.Default.BookmarkAdd) { dialog = "Abschnitt" }; line("Neuer Ordner", Icons.Default.CreateNewFolder) { dialog = "Ordner" } }
        if (page) line(if (e.meta.optBoolean("star")) "Favorit entfernen" else "Favorit", Icons.Default.Star) { store.star(id) }
        if (!page) line("Farbe", Icons.Default.Palette) { dialog = "farbe" }
        if (!whole) {
            line("Nach oben", Icons.Default.ArrowUpward) { store.shift(id, -1) }
            line("Nach unten", Icons.Default.ArrowDownward) { store.shift(id, 1) }
            line("Verschieben", Icons.Default.DriveFileMove) { dialog = "ort" }
        }
        if (whole) line("Lernkarten", Icons.Default.Style) { core.go(Place.Cards(id)) }
        if (whole && store.book(id)?.born == 0L && core.api.signedIn) line("Mit Mac und iPad abgleichen", Icons.Default.Sync) { core.link(id) }
        line("Löschen", Icons.Default.Delete) { dialog = "weg" }
    }
    val shut = { dialog = "" }
    when (dialog) {
        "name" -> Ask("Umbenennen", store.title(id), close = shut) { core.attempt { store.rename(id, it) } }
        "Abschnitt", "Ordner" -> dialog.let { k -> Ask("Neuer $k", action = "Anlegen", close = shut) { core.attempt { store.addNode(book, id, k, it) } } }
        "weg" -> Confirm("„${store.title(id)}“ löschen?", (if (page) "Die Seite" else "Der Inhalt") + " kommt für 30 Tage in das Archiv dieses Geräts." + if ((store.book(book)?.born ?: 0) > 0) " Auf Mac, iPad und Server wird er beim Abgleich entfernt." else "", "Löschen", shut) {
            if (!whole) core.attempt { store.remove(id) }
            else core.deleteBook(id)
        }
        "farbe" -> AlertDialog(shut, { TextButton(shut) { Text("Fertig") } }, title = { Text("Farbe") }, text = { Swatches(Store.palette, "%06X".format(store.color(id) and 0xFFFFFF)) { shut(); core.attempt { store.paint(id, it) } } })
        "ort" -> {
            val t = store.tree(book)
            val own = if (page) t.home(id) else t.parent(id)
            val places = t.branch(book).filter { it != own && (page || t.nodes[it]?.kind != "Abschnitt" && id !in t.chain(it)) }
            AlertDialog(shut, { TextButton(shut) { Text("Abbrechen") } }, title = { Text("Verschieben nach") }, text = {
                if (places.isEmpty()) Text("In diesem Heft gibt es keinen anderen Ort. Lege zuerst einen Abschnitt an.")
                else LazyColumn { items(places) { p -> ListItem({ Text(store.title(p)) }, Modifier.clickable { shut(); core.attempt { store.move(id, p) } }.padding(start = ((t.chain(p).size - 1) * 14).dp), colors = ListItemDefaults.colors(containerColor = Color.Transparent)) } }
            })
        }
    }
}
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun Swatches(colors: List<String>, now: String, choose: (String) -> Unit) = FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
    for (c in colors) Box(Modifier.size(48.dp).clip(CircleShape).clickable(onClickLabel = "Farbe $c") { choose(c) }, Alignment.Center) {
        Box(Modifier.size(if (c == now) 40.dp else 32.dp).background(Color(rgb(c)), CircleShape).border(if (c == now) 3.dp else 1.dp, if (c == now) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant, CircleShape))
    }
}

// MARK: Pages of a notebook

private class Row_(val id: String, val depth: Int, val page: Boolean, val number: Int = 0)
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun PagesScreen(core: Core, bar: SnackbarHostState, book: String) {
    core.tick
    val store = core.store
    if (store.entry(book) == null) { LaunchedEffect(book) { if (core.path.last() == Place.Pages(book)) core.back() }; return }
    val tree = store.tree(book)
    val closed = core.folded
    var menu by remember { mutableStateOf("") }
    val rows = buildList {
        var n = 0
        fun walk(id: String, depth: Int) {
            for (p in tree.pages(id)) add(Row_(p, depth + tree.level(p), true, ++n))
            for (c in tree.children(id)) { add(Row_(c, depth, false)); if (closed[c] != true) walk(c, depth + 1) else n += tree.branch(c).sumOf { tree.pages(it).size } }
        }
        walk(book, 0)
    }
    Scaffold(
        topBar = { Bar(core, store.title(book)) { SyncSign(core); Box { IconButton({ menu = book }) { Icon(Icons.Default.MoreVert, "Weitere Funktionen") }; NodeMenu(core, book, book, menu == book) { menu = "" } } } },
        floatingActionButton = { ExtendedFloatingActionButton({ Text("Neue Seite") }, { Icon(Icons.Default.Add, "Neue Seite") }, { core.attempt { core.write(store.addPage(book, book, null)) } }) },
        snackbarHost = { SnackbarHost(bar) },
    ) { inside ->
        LazyColumn(Modifier.fillMaxSize().padding(inside), core.roll(book), contentPadding = PaddingValues(bottom = 96.dp)) {
            if (rows.isEmpty()) item { Text("Dieses Heft ist noch leer.", Modifier.padding(24.dp), color = MaterialTheme.colorScheme.onSurfaceVariant) }
            items(rows, { it.id }) { r ->
                val open = { if (r.page) core.go(Place.Sheet(r.id)) else core.fold(r.id) }
                Row(Modifier.fillMaxWidth().combinedClickable(onLongClick = { menu = r.id }, onClick = open).padding(start = (16 + 16 * r.depth.coerceAtMost(6)).dp, end = 4.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (r.page) {
                        Thumb(core, r.id, Modifier.size(66.dp, 84.dp))
                        Column(Modifier.weight(1f).padding(start = 14.dp)) {
                            Text("Seite ${r.number}", color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.labelMedium)
                            Text(store.title(r.id).ifEmpty { "Ohne Titel" }, maxLines = 2, overflow = TextOverflow.Ellipsis, fontWeight = FontWeight.Medium)
                            store.entry(r.id)?.meta?.let { if (!it.isNull("assignment")) Text("Kursaufgabe · nur ansehen", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                        }
                        if (store.entry(r.id)?.meta?.optBoolean("star") == true) Icon(Icons.Default.Star, "Favorit", tint = Color(0xFFD99A00))
                    } else {
                        Icon(Icons.Default.ChevronRight, if (closed[r.id] == true) "Zugeklappt" else "Aufgeklappt", Modifier.rotate(if (closed[r.id] == true) 0f else 90f))
                        Icon(if (tree.nodes[r.id]?.kind == "Abschnitt") Icons.Default.Bookmark else Icons.Default.Folder, null, Modifier.padding(horizontal = 8.dp), tint = Color(store.color(r.id)))
                        Text(store.title(r.id), Modifier.weight(1f).padding(vertical = 12.dp), maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleMedium)
                    }
                    Box { IconButton({ menu = r.id }) { Icon(Icons.Default.MoreVert, "Weitere Funktionen zu ${store.title(r.id)}") }; NodeMenu(core, book, r.id, menu == r.id) { menu = "" } }
                }
            }
        }
    }
}

// MARK: Account, archive, search

@Composable
fun AccountScreen(core: Core, bar: SnackbarHostState) {
    core.state
    var server by rememberSaveable { mutableStateOf(core.api.server) }
    var login by rememberSaveable { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var trouble by remember { mutableStateOf("") }
    var leaving by remember { mutableStateOf(false) }
    var unreadable by remember { mutableStateOf<String?>(null) }
    var signedIn by remember { mutableStateOf(core.api.signedIn) }
    Scaffold(topBar = { Bar(core, "Konto") }, snackbarHost = { SnackbarHost(bar) }) { inside ->
        Column(Modifier.fillMaxSize().padding(inside).imePadding().verticalScroll(rememberScrollState()).padding(24.dp), Arrangement.spacedBy(14.dp)) {
            if (signedIn) {
                Text(core.api.name, style = MaterialTheme.typography.headlineSmall)
                Text(core.api.server, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Text(when (core.state) { Sync.State.Working -> "Wird abgeglichen …"; Sync.State.Done -> "Alles ist abgeglichen."; Sync.State.Local -> ""; else -> core.trouble }, color = if (core.state == Sync.State.Problem) MaterialTheme.colorScheme.error else LocalContentColor.current)
                Button({ core.sync.soon(0) }, enabled = core.state != Sync.State.Working) { Text("Jetzt abgleichen") }
                Text("Abgeglichen werden alle Hefte, bei denen am Mac oder iPad „Abgleichen“ eingeschaltet ist, und die Hefte, die du hier dafür freigibst.", color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
                OutlinedButton({ leaving = true }, enabled = !busy) { Text("Abmelden") }
            } else {
                Text("Mit einem Inkadium-Konto liegen dieselben Hefte auf Mac, iPad und diesem Gerät. Ohne Konto bleibt alles nur hier.")
                OutlinedTextField(login, { login = it }, Modifier.fillMaxWidth(), label = { Text("Benutzername oder E-Mail") }, singleLine = true, keyboardOptions = KeyboardOptions(KeyboardCapitalization.None, false, KeyboardType.Email, ImeAction.Next))
                OutlinedTextField(password, { password = it }, Modifier.fillMaxWidth(), label = { Text("Passwort") }, singleLine = true, visualTransformation = PasswordVisualTransformation(), keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Next))
                OutlinedTextField(server, { server = it }, Modifier.fillMaxWidth(), label = { Text("Server") }, singleLine = true, keyboardOptions = KeyboardOptions(KeyboardCapitalization.None, false, KeyboardType.Uri, ImeAction.Done))
                Button({
                    busy = true
                    trouble = ""
                    core.sync.run({ core.api.signIn(server, login, password) }) { r ->
                        busy = false
                        r.onSuccess { password = ""; signedIn = true; core.sync.soon(0); core.say("Angemeldet. Deine Hefte werden geladen.") }.onFailure { trouble = if (it is ServerError) it.message!! else "Keine Verbindung zu diesem Server." }
                    }
                }, Modifier.fillMaxWidth(), enabled = !busy && login.isNotBlank() && password.isNotEmpty()) { Text(if (busy) "Anmelden …" else "Anmelden") }
            }
            if (trouble.isNotEmpty()) Text(trouble, color = MaterialTheme.colorScheme.error)
            if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
        }
    }
    if (leaving) Confirm("Abmelden?", "Die abgeglichenen Hefte verschwinden von diesem Gerät. Auf dem Server bleiben sie erhalten.", "Abmelden", { leaving = false }) {
        busy = true
        core.sync.run(core.sync::signOut) { r -> busy = false; r.onSuccess { signedIn = false; trouble = "" }.onFailure { if (it is Unreadable) unreadable = it.message else trouble = it.message ?: "Abmelden hat nicht geklappt." } }
    }
    unreadable?.let { text -> Confirm("Unlesbare Kursseite", text, "Trotzdem abmelden", { unreadable = null }) {
        busy = true
        core.sync.run({ core.courses.unreadable().forEach(core.courses::setAside); core.sync.signOut() }) { r -> busy = false; r.onSuccess { signedIn = false; trouble = "" }.onFailure { trouble = it.message ?: "Abmelden hat nicht geklappt." } }
    } }
}

@Composable
fun ArchiveScreen(core: Core, bar: SnackbarHostState) {
    core.tick
    val list = core.store.archive()
    var gone by remember { mutableStateOf<Trash?>(null) }
    Scaffold(topBar = { Bar(core, "Archiv") }, snackbarHost = { SnackbarHost(bar) }) { inside ->
        LazyColumn(Modifier.fillMaxSize().padding(inside)) {
            item { Text("Was du auf diesem Gerät löschst, bleibt hier 30 Tage.", Modifier.padding(16.dp, 8.dp), color = MaterialTheme.colorScheme.onSurfaceVariant) }
            items(list, { it.id }) { t ->
                ListItem({ Text(t.title.ifEmpty { "Ohne Titel" }) }, supportingContent = { Text(t.kind + " · " + android.text.format.DateUtils.getRelativeTimeSpanString(t.at)) }, trailingContent = {
                    Row { TextButton({ core.attempt { core.store.restore(t); core.say("„${t.title}“ ist zurück.") } }) { Text("Zurückholen") }; IconButton({ gone = t }) { Icon(Icons.Default.DeleteForever, "Endgültig löschen") } }
                })
            }
        }
    }
    gone?.let { t -> Confirm("Endgültig löschen?", "„${t.title}“ lässt sich danach nicht mehr zurückholen.", "Löschen", { gone = null }) { core.store.erase(t) } }
}

@Composable
fun SearchScreen(core: Core, bar: SnackbarHostState) {
    var query by rememberSaveable { mutableStateOf("") }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    val found by produceState(emptyList<Pair<Entry, String>>(), query) {
        val q = query.trim()
        if (q.length < 2) { value = emptyList(); return@produceState }
        kotlinx.coroutines.delay(250)
        value = withContext(Dispatchers.IO) {
            core.store.pages().mapNotNull { e ->
                kotlin.coroutines.coroutineContext.let { if (it[kotlinx.coroutines.Job]?.isActive == false) return@withContext emptyList() }
                if (e.meta.text("name")?.contains(q, true) == true) return@mapNotNull e to ""
                val p = core.store.page(e.id) ?: return@mapNotNull null
                val text = p.items.firstOrNull { it.value.contains(q, true) }?.value ?: p.j.text("pdfText")?.takeIf { it.contains(q, true) } ?: return@mapNotNull null
                val i = text.indexOf(q, ignoreCase = true)
                e to text.substring(maxOf(0, i - 30), minOf(text.length, i + 60)).replace('\n', ' ')
            }.sortedBy { it.second.isNotEmpty() }
        }
    }
    Scaffold(topBar = { Bar(core, "Suchen") }, snackbarHost = { SnackbarHost(bar) }) { inside ->
        Column(Modifier.fillMaxSize().padding(inside)) {
            OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth().padding(16.dp, 4.dp).focusRequester(focus), placeholder = { Text("In allen Heften suchen") }, singleLine = true, leadingIcon = { Icon(Icons.Default.Search, null) })
            LazyColumn(Modifier.imePadding()) {
                if (query.trim().length > 1 && found.isEmpty()) item { Text("Nichts gefunden. Handschrift wird nicht durchsucht.", Modifier.padding(16.dp), color = MaterialTheme.colorScheme.onSurfaceVariant) }
                items(found, { it.first.id }) { (e, text) -> ListItem({ Text(core.store.title(e.id)) }, Modifier.clickable { core.go(Place.Sheet(e.id)) }, supportingContent = { Text(core.store.title(e.book) + if (text.isEmpty()) "" else " · $text", maxLines = 2) }, leadingContent = { Thumb(core, e.id, Modifier.size(44.dp, 56.dp)) }) }
            }
        }
    }
}
