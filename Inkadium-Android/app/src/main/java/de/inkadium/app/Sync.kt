package de.inkadium.app

import android.content.Context
import android.net.ConnectivityManager
import android.os.Handler
import android.os.Looper
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/** Keeps the notebooks of this device and of the server in step. All of it runs on one thread of its own. */
class Sync(context: Context, private val store: Store, private val api: Api) {
    enum class State { Local, Working, Done, Waiting, Problem }
    private val worker = Executors.newSingleThreadScheduledExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val net = context.getSystemService(ConnectivityManager::class.java)
    private var next: ScheduledFuture<*>? = null
    private var pause = 0L
    @Volatile private var visible = false
    /** State and message, on the main thread. */
    var told: (State, String) -> Unit = { _, _ -> }
    /** A short note for the person. */
    var note: (String) -> Unit = {}

    /** Checks what else has to be sent before signing out, and returns how to tidy up. */
    var leaves: () -> () -> Unit = { {} }
    private fun tell(s: State, text: String = "") { main.post { told(s, text) } }
    fun shown(on: Boolean) { visible = on; soon(0) }
    @Synchronized fun soon(after: Long = 1200) {
        if (!api.signedIn) return tell(State.Local)
        next?.cancel(false)
        next = worker.schedule(::round, after, TimeUnit.MILLISECONDS)
    }
    /** Runs a task between two rounds, for signing in and out. */
    fun <T> run(work: () -> T, done: (Result<T>) -> Unit) { worker.execute { runCatching(work).let { r -> main.post { done(r) } } } }

    fun round() {
        if (!api.signedIn) return tell(State.Local)
        tell(State.Working)
        val wait = try {
            for (n in 0 until 6) { fetch(); if (send(n > 1)) break }
            pause = 0
            if (store.unsaved()) 1200L else { tell(State.Done); files(); 20000L }
        } catch (e: Exception) {
            store.told()
            val offline = e is IOException && e !is ServerError
            tell(if (offline) State.Waiting else State.Problem, if (offline) "Keine Verbindung" else e.message ?: "Der Abgleich ist fehlgeschlagen.")
            // After an error later and later. An access that has ended does not come back by itself.
            pause = if ((e as? ServerError)?.status in setOf(401, 402, 403, 507)) 600000 else (pause * 2).coerceIn(4000, 60000)
            pause
        }
        if (visible || store.unsaved()) soon(wait)
    }
    private fun fetch() {
        val list = api.call("books").getJSONArray("books").objects()
        for (b in list) {
            val id = b.getString("id")
            val old = store.book(id)
            if (old == null || old.born != b.getLong("born") && old.born > 0) {
                // Switched off and on again somewhere: a new start on the server.
                if (old != null) store.unlink(id)
                if (store.book(id) == null) store.note(Book(id, b.getLong("born"), 0, b.getString("title")))
            }
        }
        var copies = 0
        var more = true
        val cursors = mutableMapOf<String, Long>()
        val drops = mutableMapOf<String, MutableList<JSONObject>>()
        var moved = false
        while (more) {
            val books = store.synced().take(500)
            if (books.isEmpty()) break
            val d = api.call("pull") { put("books", array(books.map { JSONObject().put("id", it.id).put("since", cursors[it.id] ?: it.cursor).put("born", it.born) })) }
            val got = d.getJSONArray("books").objects()
            more = d.optBoolean("more") && got.any { (it.optJSONArray("entries")?.length() ?: 0) > 0 }
            for (b in got) {
                val id = b.getString("id")
                moved = true
                if (b.optBoolean("gone")) { drops.remove(id); cursors.remove(id); store.unlink(id); continue }
                for (e in b.getJSONArray("entries").objects()) {
                    if (e.getString("kind") == "node" && e.isNull("body")) {
                        drops.getOrPut(id) { mutableListOf() }.add(e)
                    } else if (store.take(id, e.getString("id"), e.getString("kind"), e.getLong("rev"), e.text("body")?.let(::JSONObject), e.getJSONArray("files"))) copies++
                }
                val at = b.getLong("since")
                if (id in drops) cursors[id] = at else store.cursor(id, at)
            }
        }
        // Children can arrive in a later batch.
        for ((book, nodes) in drops) {
            val tree = store.tree(book)
            for (e in nodes.sortedByDescending { tree.chain(it.getString("id")).size })
                store.take(book, e.getString("id"), "node", e.getLong("rev"), null, e.getJSONArray("files"))
        }
        for ((id, at) in cursors) store.cursor(id, at)
        if (moved) store.told()
        if (copies > 0) main.post { note(if (copies == 1) "Eine Seite wurde an zwei Geräten geändert. Dein Stand liegt als Kopie daneben." else "$copies Seiten wurden an zwei Geräten geändert. Dein Stand liegt jeweils als Kopie daneben.") }
    }
    /** False if something changed on the server in the meantime. */
    private fun send(stuck: Boolean): Boolean {
        var clean = true
        var problem: IOException? = null
        for (b in store.synced()) {
            val list = store.outgoing(b.id).toMutableList()
            var cursor = b.cursor
            while (list.isNotEmpty()) {
                val part = mutableListOf<Triple<Store.Out, String?, List<Pair<String, String>>>>()
                var size = 0
                while (list.isNotEmpty() && part.size < 500 && (size < 5_000_000 || part.isEmpty())) {
                    val o = store.out(list.removeAt(0)) ?: continue
                    if (o.body != null && o.body.optInt("v", 1) > newest) continue
                    val files = if (o.kind == "page" && o.body != null) Page(o.body).media.mapNotNull { n -> store.hash(n)?.let { n to it } } else emptyList()
                    // Without its pictures a page waits, the others go on.
                    try { upload(files.map { it.second }.distinct()) } catch (e: IOException) { if (e !is ServerError) throw e; problem = e; continue }
                    val text = o.body?.toString()
                    part += Triple(o, text, files)
                    size += text?.length ?: 0
                }
                if (part.isEmpty()) continue
                val r = api.call("push") {
                    put("book", b.id).put("born", b.born).put("title", store.title(b.id).ifEmpty { b.title }.take(300))
                    put("entries", array(part.map { (o, text, files) -> JSONObject().put("id", o.id).put("kind", o.kind).put("base", o.rev).put("body", text ?: JSONObject.NULL).put("files", array(files.map { JSONObject().put("name", it.first).put("hash", it.second) })) }))
                }
                var all = true
                var last = 0L
                r.getJSONArray("results").objects().forEachIndexed { i, x -> if (x.optBoolean("conflict")) all = false else { store.sent(part[i].first, x.getLong("rev")); last = maxOf(last, x.getLong("rev")) } }
                // Nothing from others in between: there is no need to fetch the own entries again.
                if (all && r.getLong("before") <= cursor) cursor = maxOf(cursor, last)
                if (!all && stuck) cursor = 0
                store.cursor(b.id, cursor)
                clean = clean && all
            }
        }
        problem?.let { throw it }
        return clean
    }
    private fun upload(hashes: List<String>) {
        if (hashes.isEmpty()) return
        val r = api.call("blobs") { put("hashes", array(hashes)) }
        for (m in r.getJSONArray("missing").objects()) {
            val f = store.file(m.getString("hash"))
            if (!f.exists()) throw ServerError(404, "Eine Datei fehlt auf diesem Gerät und auf dem Server.")
            api.upload(m.getString("hash"), f, m.getLong("offset"), r.getInt("chunk"))
        }
    }
    /** Pictures and PDF for later without a connection. Not at the cost of mobile data. */
    private fun files() {
        if (net?.isActiveNetworkMetered != false) return
        for (hash in store.missingFiles()) {
            if (!visible) return
            try { load(hash) } catch (e: ServerError) { continue }
        }
    }
    /** Fetches one file. It counts only when it arrived completely. */
    fun load(hash: String): File {
        val f = store.file(hash)
        if (f.exists()) return f
        if (!api.signedIn) throw ServerError(404, "Diese Datei liegt nicht auf diesem Gerät.")
        val part = File.createTempFile("laden", null, store.media)
        try {
            api.download(hash, part)
            if (store.sha(part) != hash) throw IOException("Die Datei kam beschädigt an.")
            part.renameTo(f)
        } finally {
            part.delete()
        }
        return f
    }
    fun share(book: String) {
        val born = api.call("bookOn") { put("book", book).put("title", store.title(book).ifEmpty { "Heft" }.take(300)) }.getLong("born")
        store.link(book, born)
    }
    fun signOut() {
        round()
        if (store.unsaved()) throw IOException("Es ist noch nicht alles abgeglichen. Bitte mit Verbindung erneut abmelden.")
        val tidy = leaves()
        store.leave()
        api.signOut()
        tidy()
        tell(State.Local)
    }
}
