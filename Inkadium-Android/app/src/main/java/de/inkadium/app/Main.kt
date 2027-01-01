package de.inkadium.app

import android.app.Application
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color

sealed interface Place {
    data object Library : Place
    data class Pages(val book: String) : Place
    data class Sheet(val page: String) : Place
    data object Account : Place
    data object Archive : Place
    data object Search : Place
    data class Cards(val book: String, val draft: String = "") : Place
    data object Courses : Place
    data class Course(val id: String) : Place
    data class Work(val course: String, val page: String) : Place
}

/** Lives as long as the app and connects its parts. */
class Core(app: Application, safe: Safe = Vault) {
    val api = Api(app, safe)
    val store = Store(app)
    val sync = Sync(app, store, api)
    val media = Media(store, sync)
    val output = Output(app, store, media)
    val views = HashMap<String, SheetView.View3>()
    val deleting = mutableSetOf<String>()
    val path = mutableStateListOf<Place>(Place.Library)
    /** Counts changes of lists. */
    var tick by mutableIntStateOf(0)
    var state by mutableStateOf(Sync.State.Local)
    var trouble by mutableStateOf("")
    var note by mutableStateOf<String?>(null)
    /** What a shortcut asked for. */
    var quick by mutableStateOf(false)
    /** Presentation mode goes on from page to page. */
    var showing by mutableStateOf(false)
    /** What an open page has to save before the app is left. */
    var leaving: (() -> Unit)? = null
    val courses = Courses(app, api)
    private val look = app.getSharedPreferences("ansicht", android.content.Context.MODE_PRIVATE)
    /** What was folded or unfolded by hand. It stays that way, also after a restart. */
    val folded = androidx.compose.runtime.mutableStateMapOf<String, Boolean>().apply { look.getStringSet("gefaltet", null)?.forEach { put(it, true) } }
    fun fold(key: String) {
        if (folded.remove(key) == null) folded[key] = true
        look.edit().putStringSet("gefaltet", folded.keys.toSet()).apply()
    }

    init {
        store.heard = { tick++ }
        store.wanted = { sync.soon() }
        sync.told = { s, text -> state = s; trouble = text }
        sync.note = ::say
        sync.leaves = { if (courses.unsent()) throw java.io.IOException("Eine Kursseite ist noch nicht gesendet. Bitte öffne sie und sichere sie zuerst."); { courses.clear() } }
        if (!api.signedIn) state = Sync.State.Local
    }
    fun say(text: String) { note = text }
    val desk = Desk(look)
    /** How far each list was scrolled. Coming back shows the same place. */
    private val rolled = HashMap<String, androidx.compose.foundation.lazy.LazyListState>()
    fun roll(key: String) = rolled.getOrPut(key) { androidx.compose.foundation.lazy.LazyListState() }
    /** Pages in the order they were last opened. */
    var recent by mutableStateOf(look.getString("zuletzt", null)?.split(' ').orEmpty())
        private set
    fun seen(page: String) {
        recent = (listOf(page) + (recent - page)).take(20)
        look.edit().putString("zuletzt", recent.joinToString(" ")).apply()
    }
    /** What another app shared. */
    var incoming by mutableStateOf<Incoming?>(null)
    /** A page of a list is looked at first. */
    fun go(p: Place) { if (p is Place.Sheet) desk.tool = Tool.Hand; if (path.last() != p) path += p }
    /** A new page is there to be written on. */
    fun write(page: String) { turn(page); desk.tool = Tool.Pen }
    fun back() { if (showing) { showing = false; return }; if (path.size > 1) path.removeAt(path.size - 1) }
    /** From page to page the way back leads to the list. */
    fun turn(page: String) { if (path.last() is Place.Sheet) path[path.size - 1] = Place.Sheet(page) else go(Place.Sheet(page)) }
}
class App : Application() { val core by lazy { Core(this) } }

class MainActivity : ComponentActivity() {
    private val core get() = (application as App).core
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        enableEdgeToEdge()
        if (state == null && (intent.flags and android.content.Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) == 0) asked(intent)
        setContent { Look { Root(core) } }
    }
    override fun onNewIntent(intent: android.content.Intent) { super.onNewIntent(intent); asked(intent) }
    private fun asked(i: android.content.Intent?) { if (i?.action == "de.inkadium.app.NOTIZ") core.quick = true else if (i != null) incoming(this, i)?.let { core.incoming = it } }
    override fun onStart() { super.onStart(); core.sync.shown(true) }
    override fun onStop() {
        core.sync.shown(false)
        core.desk.save()
        runCatching { core.leaving?.invoke() }.onFailure { core.say("Die letzte Änderung ließ sich nicht sichern.") }
        // Nothing drawn may get lost when the system ends the app.
        runCatching { core.store.flush() }.onFailure { core.say("Der Speicher ist voll. Die letzte Änderung wurde nicht gesichert.") }
        super.onStop()
    }
}

@Composable
fun Look(content: @Composable () -> Unit) {
    val light = lightColorScheme(
        primary = Color(0xFF0F6470), onPrimary = Color.White, primaryContainer = Color(0xFFCDEDF0), onPrimaryContainer = Color(0xFF00363D), secondary = Color(0xFF34767F), secondaryContainer = Color(0xFFD9F1F2), onSecondaryContainer = Color(0xFF10363B),
        background = Color(0xFFF6FBFB), surface = Color(0xFFF6FBFB), surfaceVariant = Color(0xFFE2ECED), surfaceContainer = Color(0xFFEAF2F3), surfaceContainerHigh = Color(0xFFE4EEEF), surfaceContainerLow = Color(0xFFF0F7F7), onSurfaceVariant = Color(0xFF45565A), error = Color(0xFFB3261E),
    )
    val dark = darkColorScheme(
        primary = Color(0xFF7FD3DC), onPrimary = Color(0xFF00363D), primaryContainer = Color(0xFF174750), onPrimaryContainer = Color(0xFFCDEDF0), secondary = Color(0xFF9CCDD3), secondaryContainer = Color(0xFF26474C), onSecondaryContainer = Color(0xFFD9F1F2),
        background = Color(0xFF151A1C), surface = Color(0xFF151A1C), surfaceVariant = Color(0xFF364447), surfaceContainer = Color(0xFF1E2528), surfaceContainerHigh = Color(0xFF283134), surfaceContainerLow = Color(0xFF1A2022), onSurfaceVariant = Color(0xFFBCC9CC),
    )
    MaterialTheme(if (isSystemInDarkTheme()) dark else light) { Surface(content = content) }
}

@Composable
fun Root(core: Core) {
    val bar = androidx.compose.runtime.remember { SnackbarHostState() }
    LaunchedEffect(core.note) { core.note?.let { bar.showSnackbar(it); core.note = null } }
    BackHandler(core.path.size > 1 || core.showing) { core.back() }
    core.incoming?.let { ReceiveDialog(core, it) }
    when (val p = core.path.last()) {
        Place.Library -> LibraryScreen(core, bar)
        is Place.Pages -> PagesScreen(core, bar, p.book)
        is Place.Sheet -> androidx.compose.runtime.key(p.page) { SheetScreen(core, bar, p.page) }
        Place.Account -> AccountScreen(core, bar)
        Place.Archive -> ArchiveScreen(core, bar)
        Place.Search -> SearchScreen(core, bar)
        is Place.Cards -> CardsScreen(core, bar, p.book, p.draft)
        Place.Courses -> CoursesScreen(core, bar)
        is Place.Course -> androidx.compose.runtime.key(p.id) { CourseScreen(core, bar, p.id) }
        is Place.Work -> androidx.compose.runtime.key(p.page) { WorkScreen(core, bar, p.course, p.page) }
    }
}
