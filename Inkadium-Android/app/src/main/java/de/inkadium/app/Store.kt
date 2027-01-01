package de.inkadium.app

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.os.Handler
import android.os.Looper
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream

/** A notebook. "born" is the number the server gave it, 0 for one that stays on this device. */
class Book(val id: String, val born: Long, val cursor: Long, val title: String)
/** One page, folder, order or card, without the content of a page. */
class Entry(val id: String, val book: String, val kind: String, val rev: Long, val changed: Boolean, val gone: Boolean, val meta: JSONObject)
class Trash(val id: String, val at: Long, val kind: String, val title: String, val book: String)

/** The page that is open. It lives in memory, the database follows a moment later. */
class Live(val id: String, page: Page) {
    val ref = AtomicReference(page)
    @Volatile var saved: Page = page
    val page: Page get() = ref.get()
}

/**
 * Everything on this device. Each change goes to the database first, the server follows.
 * An entry that was changed keeps the version of the server it is based on, so that both can be combined.
 */
class Store(context: Context) {
    private val base = context.filesDir
    val media = File(base, "medien").apply { mkdirs() }
    private val helper = object : SQLiteOpenHelper(context, "hefte.sqlite", null, 1) {
        override fun onConfigure(db: SQLiteDatabase) { db.enableWriteAheadLogging() }
        override fun onCreate(db: SQLiteDatabase) {
            db.execSQL("create table books(id text primary key, born integer not null, cursor integer not null, title text not null)")
            db.execSQL("create table entries(id text primary key, book text not null, kind text not null, rev integer not null, changed integer not null, meta text not null, body blob, base blob, files text not null default '[]')")
            db.execSQL("create index entries_book on entries(book)")
            db.execSQL("create table names(name text primary key, hash text not null)")
            db.execSQL("create table trash(id text primary key, at integer not null, kind text not null, title text not null, book text not null, body blob not null)")
        }
        override fun onUpgrade(db: SQLiteDatabase, old: Int, new: Int) = Unit
        override fun onOpen(db: SQLiteDatabase) { db.execSQL("create table if not exists kept(id text primary key, at integer not null, kind text not null, title text not null, book text not null, body blob not null)") }
    }
    private val db by lazy { helper.writableDatabase }
    private val main = Handler(Looper.getMainLooper())
    val worker = Executors.newSingleThreadScheduledExecutor()
    private val books = LinkedHashMap<String, Book>()
    private val entries = HashMap<String, Entry>()
    private val names = HashMap<String, String>()
    private val trees = HashMap<String, Tree>()
    @Volatile var live: Live? = null
        private set
    /** Called on the main thread after a change. */
    var heard: () -> Unit = {}
    /** Something for the server is waiting. */
    var wanted: () -> Unit = {}

    init {
        synchronized(this) {
            db.rawQuery("select id,born,cursor,title from books", null).use { while (it.moveToNext()) books[it.getString(0)] = Book(it.getString(0), it.getLong(1), it.getLong(2), it.getString(3)) }
            db.rawQuery("select id,book,kind,rev,changed,body is null,meta from entries", null).use {
                while (it.moveToNext()) entries[it.getString(0)] = Entry(it.getString(0), it.getString(1), it.getString(2), it.getLong(3), it.getInt(4) != 0, it.getInt(5) != 0, JSONObject(it.getString(6)))
            }
            db.rawQuery("select name,hash from names", null).use { while (it.moveToNext()) names[it.getString(0)] = it.getString(1) }
            db.delete("trash", "at<?", arrayOf("${System.currentTimeMillis() - 30 * 86400000L}"))
        }
    }
    private fun hear() { trees.clear(); main.post { heard() } }

    // MARK: Contents

    private fun zip(text: String): ByteArray = ByteArrayOutputStream().also { o -> GZIPOutputStream(o).use { it.write(text.toByteArray()) } }.toByteArray()
    /** A row may be larger than what Android hands over at once, so it comes in parts. */
    private fun blob(table: String, column: String, id: String): JSONObject? {
        val out = ByteArrayOutputStream()
        while (true) {
            val part = db.rawQuery("select substr($column,${out.size() + 1},900000) from $table where id=?", arrayOf(id)).use { if (it.moveToFirst() && !it.isNull(0)) it.getBlob(0) else null } ?: break
            if (part.isEmpty()) break
            out.write(part)
            if (part.size < 900000) break
        }
        if (out.size() == 0) return null
        return JSONObject(String(GZIPInputStream(ByteArrayInputStream(out.toByteArray())).use(InputStream::readBytes)))
    }
    /** What lists need to know. Pages are read only when somebody opens them. */
    private fun meta(kind: String, body: JSONObject?): JSONObject = when (kind) {
        "page" -> JSONObject().apply { body?.obj("page")?.let { p ->
            for (k in listOf("name", "node", "parent", "star", "course", "assignment")) if (!p.isNull(k)) put(k, if (k == "assignment") true else p.get(k))
        } }
        "card" -> JSONObject()
        else -> body ?: JSONObject()
    }
    @Synchronized fun body(id: String): JSONObject? = live?.takeIf { it.id == id }?.page?.json() ?: blob("entries", "body", id)
    @Synchronized fun page(id: String): Page? = live?.takeIf { it.id == id }?.page ?: blob("entries", "body", id)?.let(::Page)

    /** Writes own content. The version of the server stays beside it until both are the same again. */
    @Synchronized private fun set(book: String, id: String, kind: String, body: JSONObject?) {
        val old = entries[id]
        if (body == null && old != null && old.rev == 0L) {
            db.delete("entries", "id=?", arrayOf(id))
            entries.remove(id)
            return
        }
        if (old == null) {
            if (body == null) return
            db.insertOrThrow("entries", null, ContentValues().apply { put("id", id); put("book", book); put("kind", kind); put("rev", 0); put("changed", 1); put("meta", "{}") })
        } else if (!old.changed) db.execSQL("update entries set base=body, changed=1 where id=?", arrayOf(id))
        val meta = meta(kind, body)
        db.update("entries", ContentValues().apply {
            put("book", book)
            put("meta", meta.toString())
            if (body == null) putNull("body") else put("body", zip(body.toString()))
        }, "id=?", arrayOf(id))
        entries[id] = Entry(id, book, kind, old?.rev ?: 0, true, body == null, meta)
    }

    // MARK: The open page

    @Synchronized fun open(id: String): Live? {
        live?.takeIf { it.id == id }?.let { return it }
        flush()
        live = page(id)?.let { Live(id, it) }
        return live
    }
    @Synchronized fun close() { flush(); live = null }
    private var due: java.util.concurrent.ScheduledFuture<*>? = null
    /** Changes the open page at once. Writing it down happens beside the drawing. */
    fun commit(l: Live, change: (Page) -> Page) {
        synchronized(l) { l.ref.updateAndGet { change(it) } }
        due?.cancel(false)
        due = worker.schedule({ runCatching { flush() }; if (l === live) wanted() }, 600, TimeUnit.MILLISECONDS)
    }
    @Synchronized fun flush() { live?.let(::settle) }
    /** Also for a page that was left a moment ago. */
    @Synchronized fun settle(l: Live) {
        val now = l.page
        if (now === l.saved) return
        val e = entries[l.id]?.takeIf { !it.gone && it.kind == "page" } ?: return
        // Older apps must not lose the place of a subpage.
        set(e.book, l.id, "page", now.json().put("v", maxOf(now.body.optInt("v", 1), if (now.j.isNull("parent")) 1 else 2)))
        l.saved = now
        hear()
    }

    // MARK: Lists

    @Synchronized fun library(): List<Book> = books.values.filter { entries[it.id]?.gone == false }.sortedWith(compareBy(java.text.Collator.getInstance(java.util.Locale.GERMAN)) { title(it.id) })
    @Synchronized fun book(id: String) = books[id]
    @Synchronized fun entry(id: String) = entries[id]?.takeIf { !it.gone }
    @Synchronized fun title(id: String): String = entries[id]?.let { e -> if (e.kind == "page") live?.takeIf { it.id == id }?.page?.name ?: e.meta.text("name") else e.meta.obj("node")?.text("title") } ?: ""
    @Synchronized fun color(id: String): Int = rgb(entries[id]?.meta?.text("color") ?: palette[id.up().fold(0) { h, c -> (h * 31 + c.code) % palette.size }])
    @Synchronized fun tree(book: String): Tree = trees.getOrPut(book) { Tree(book, entries.values.filter { it.book == book && !it.gone }) }
    @Synchronized fun unsaved(): Boolean = live?.let { it.page !== it.saved } == true || entries.values.any { it.changed && (books[it.book]?.born ?: 0) > 0 }
    @Synchronized fun pages(): List<Entry> = entries.values.filter { it.kind == "page" && !it.gone }

    // MARK: Changes

    fun orderID(book: String): String = sha("Reihenfolge|${book.up()}".toByteArray()).take(32).replace(Regex("^(.{8})(.{4})(.{4})(.{4})"), "$1-$2-$3-$4-")
    /** Writes the order with "ids" behind or before a place, or at the end. Every container before its contents. */
    private fun sort(book: String, ids: List<String>, before: String? = null, after: String? = null) {
        trees.clear()
        val list = tree(book).order.filter { it !in ids }.toMutableList()
        val at = if (before != null) list.indexOf(before) else if (after != null) list.indexOf(after) + 1 else list.size
        list.addAll(if (at < 0) list.size else at, ids)
        val id = orderID(book)
        val old = if (entries[id]?.gone == false) blob("entries", "body", id) else null
        fun write(l: List<String>) = set(book, id, "order", (old ?: JSONObject().put("v", 1)).with { put("order", array(l.map { it.up() })) })
        write(list)
        trees.clear()
        write(tree(book).order)
    }
    @Synchronized private fun <T> change(work: () -> T): T {
        flush()
        db.beginTransaction()
        val kept = HashMap(entries)
        try {
            return work().also { db.setTransactionSuccessful() }
        } catch (e: Exception) {
            entries.clear()
            entries.putAll(kept)
            throw e
        } finally {
            db.endTransaction()
            hear()
            wanted()
        }
    }
    private fun node(id: String, parent: String?, kind: String, name: String) =
        JSONObject().put("v", 1).put("node", JSONObject().put("id", id.up()).put("kind", kind).put("title", name).apply { if (parent != null) put("parent", parent.up()) })

    fun addBook(name: String): String = change {
        val id = newID().low()
        books[id] = Book(id, 0, 0, name)
        save(books.getValue(id))
        set(id, id, "node", node(id, null, "Heft", name))
        val page = Sheets.make(id, null)
        set(id, page.id, "page", page.json())
        sort(id, emptyList())
        id
    }
    fun addPage(book: String, node: String, name: String?, paper: String = "Endlos", grid: String = "Punkte", after: String? = null): String = change {
        val p = Sheets.make(node, name, paper, grid)
        set(book, p.id, "page", p.json())
        sort(book, listOf(p.id), after = after)
        p.id
    }
    /** One new page for each sheet of a PDF: name, paper and object. Returns the first. */
    fun addSheets(book: String, node: String, after: String, list: List<Triple<String, String, Item>>): String = change {
        val ids = list.map { (name, paper, item) -> Sheets.make(node, name, paper, "Blanko").with(listOf(item)).let { set(book, it.id, "page", it.json()); it.id } }
        sort(book, ids, after = after)
        ids.first()
    }
    fun addNode(book: String, parent: String, kind: String, name: String): String = change {
        val id = newID().low()
        set(book, id, "node", node(id, parent, kind, name))
        sort(book, listOf(id))
        id
    }
    fun rename(id: String, name: String) {
        val e = entry(id) ?: return
        if (e.kind == "page") {
            editablePage(id)
            val l = live?.takeIf { it.id == id }
            if (l != null) return commit(l) { Sheets.renamed(it, name) }
            change { page(id)?.let { set(e.book, id, "page", Sheets.renamed(it, name).json()) } }
        } else change { body(id)?.let { b -> set(e.book, id, "node", b.with { put("node", (obj("node") ?: JSONObject()).with { put("title", name) }) }) } }
    }
    private fun editablePage(id: String): Page = page(id)!!.also {
        if (it.body.optInt("v", 1) > 2) error(it.readOnly!!)
    }
    fun star(id: String) = change {
        val e = entries[id]!!
        val p = editablePage(id).edit { put("star", !optBoolean("star")) }
        set(e.book, id, "page", p.json())
        live?.takeIf { it.id == id }?.let { it.ref.set(p); it.saved = p }
    }
    fun paint(id: String, color: String) = change { set(entries[id]!!.book, id, "node", body(id)!!.with { put("color", color) }) }
    fun shift(id: String, by: Int) = change {
        val e = entries[id]!!
        val t = tree(e.book)
        val list = if (e.kind == "page") t.pages(t.home(id)).filter { t.above[it] == t.above[id] } else t.children(t.parent(id))
        val other = list.getOrNull(list.indexOf(id) + by) ?: return@change
        if (by < 0) sort(e.book, listOf(id), before = other) else sort(e.book, listOf(id), after = other)
    }
    fun move(id: String, node: String) = change {
        val e = entries[id]!!
        if (e.kind == "page") {
            // Subpages come along.
            val t = tree(e.book)
            val list = listOf(id) + t.order.filter { x -> generateSequence(t.above[x]) { t.above[it] }.contains(id) }
            for (x in list) {
                val p = editablePage(x).edit { put("node", node.up()); if (x == id) remove("parent") }
                set(e.book, x, "page", p.json().put("v", if (x == id) 1 else 2))
            }
            sort(e.book, list)
        } else if (id !in tree(e.book).chain(node)) {
            set(e.book, id, "node", body(id)!!.with { put("node", obj("node")!!.with { put("parent", node.up()) }) })
            sort(e.book, listOf(id))
        }
        live?.takeIf { it.id == id }?.let { live = null }
    }
    /** Into the archive of this device. On the other devices it disappears with the next sync. */
    fun remove(id: String) = change {
        val e = entries[id]!!
        val t = tree(e.book)
        val ids = if (e.kind == "page") listOf(id) else if (id == e.book) entries.values.filter { it.book == id && !it.gone }.map { it.id } else t.branch(id).let { b -> b + b.flatMap(t::pages) }
        val kept = JSONArray()
        for (x in ids) body(x)?.let { kept.put(JSONObject().put("id", x).put("kind", entries[x]!!.kind).put("body", it)) }
        db.insertWithOnConflict("trash", null, ContentValues().apply {
            put("id", id); put("at", System.currentTimeMillis()); put("kind", if (e.kind == "page") "Seite" else e.meta.obj("node")?.text("kind") ?: "Ordner"); put("title", title(id)); put("book", e.book); put("body", zip(JSONObject().put("entries", kept).toString()))
        }, SQLiteDatabase.CONFLICT_REPLACE)
        if (live?.id in ids) live = null
        for (x in ids) set(e.book, x, entries[x]!!.kind, null)
        if (id != e.book) sort(e.book, emptyList())
        else if (books[id]?.born == 0L) { books.remove(id); db.delete("books", "id=?", arrayOf(id)); entries.values.removeAll { it.book == id }; db.delete("entries", "book=?", arrayOf(id)) }
    }
    @Synchronized fun archive(): List<Trash> = db.rawQuery("select id,at,kind,title,book from trash order by at desc", null).use { c -> buildList { while (c.moveToNext()) add(Trash(c.getString(0), c.getLong(1), c.getString(2), c.getString(3), c.getString(4))) } }
    fun restore(t: Trash) = change {
        var book = t.book
        val list = blob("trash", "body", t.id)?.optJSONArray("entries")?.objects().orEmpty()
        if (t.id == book) { if (books[book] == null) { books[book] = Book(book, 0, 0, t.title); save(books.getValue(book)) } }
        else if (entry(book) == null) book = library().firstOrNull()?.id ?: throw IllegalStateException("Lege zuerst ein Heft an.")
        val known = list.map { it.getString("id") }.toSet() + tree(book).nodes.keys
        for (x in list) {
            val kind = x.getString("kind")
            val at = if (kind == "node") "parent" else "node"
            var body = x.getJSONObject("body")
            // The place may be gone, then it lands in the notebook itself.
            body.obj(kind)?.let { o -> if (x.getString("id") != book && (o.text(at)?.low() ?: "") !in known) body = body.with { put(kind, o.with { put(at, book.up()) }) } }
            set(book, x.getString("id"), kind, body)
        }
        sort(book, list.filter { it.getString("kind") == "page" || it.getString("kind") == "node" && it.getString("id") != book }.map { it.getString("id") })
        db.delete("trash", "id=?", arrayOf(t.id))
    }
    // MARK: Cards, templates, versions

    @Synchronized fun cards(book: String): List<Pair<String, JSONObject>> = entries.values.filter { it.book == book && it.kind == "card" && !it.gone }.sortedBy { it.id }.mapNotNull { e -> blob("entries", "body", e.id)?.let { e.id to it } }
    fun putCard(book: String, id: String, body: JSONObject?) = change { set(book, id, "card", body) }
    private fun card(id: String, front: String, back: String) = JSONObject().put("v", 1).put("card", JSONObject().put("id", id).put("book", "").put("front", front).put("back", back).put("known", false))
    fun addCard(book: String, front: String, back: String) = addCards(book, listOf(front to back))
    fun addCards(book: String, list: List<Pair<String, String>>) = change { for ((front, back) in list) newID().let { id -> set(book, id.low(), "card", card(id, front, back)) } }
    /** The last field of a kept page names the page it was taken from. */
    fun keep(kind: String, name: String, page: String) = change {
        db.insertOrThrow("kept", null, ContentValues().apply { put("id", newID()); put("at", System.currentTimeMillis()); put("kind", kind); put("title", name); put("book", page); put("body", zip(page(page)!!.json().toString())) })
        if (kind == "Version") db.execSQL("delete from kept where kind='Version' and id not in (select id from kept where kind='Version' order by at desc limit 60)")
    }
    @Synchronized fun kept(kind: String, page: String?): List<Trash> = db.rawQuery("select id,at,kind,title,book from kept where kind=? and (? is null or book=?) order by at desc".replace("? is null or ", if (page == null) "1 or " else ""), arrayOf(kind, page ?: "")).use { c -> buildList { while (c.moveToNext()) add(Trash(c.getString(0), c.getLong(1), c.getString(2), c.getString(3), c.getString(4))) } }
    fun dropKept(t: Trash) { synchronized(this) { db.delete("kept", "id=?", arrayOf(t.id)) }; hear() }
    /** A kept page becomes a new one behind "after". */
    fun unpack(t: Trash, book: String, after: String): String = change {
        val home = tree(book).home(after)
        val p = Page(blob("kept", "body", t.id)!!).edit { for (k in listOf("assignment", "course", "parent", "star")) remove(k); put("id", newID()); put("node", home.up()) }
        // The own title of the page follows the name that was given.
        val named = Sheets.renamed(p, t.title)
        set(book, named.id, "page", named.json().put("v", 1))
        sort(book, listOf(named.id), after = after)
        named.id
    }
    fun erase(t: Trash) { synchronized(this) { db.delete("trash", "id=?", arrayOf(t.id)) }; hear() }

    // MARK: Files

    fun sha(data: ByteArray): String = MessageDigest.getInstance("SHA-256").digest(data).hex()
    private fun ByteArray.hex() = joinToString("") { "%02x".format(it) }
    fun sha(f: File): String = MessageDigest.getInstance("SHA-256").also { d -> f.inputStream().use { i -> val b = ByteArray(65536); while (true) { val n = i.read(b); if (n < 0) break; d.update(b, 0, n) } } }.digest().hex()
    @Synchronized fun hash(name: String): String? = names[name]
    fun file(hash: String) = File(media, hash)
    @Synchronized fun learn(name: String, hash: String) {
        if (names[name] == hash) return
        names[name] = hash
        db.insertWithOnConflict("names", null, ContentValues().apply { put("name", name); put("hash", hash) }, SQLiteDatabase.CONFLICT_REPLACE)
    }
    /** Keeps a file under its content and gives it a name for the page. */
    fun addFile(source: InputStream, ending: String): String {
        val part = File.createTempFile("neu", null, media)
        source.use { i -> part.outputStream().use(i::copyTo) }
        val hash = sha(part)
        if (file(hash).exists()) part.delete() else part.renameTo(file(hash))
        val name = newID() + "." + ending.lowercase().takeIf { Regex("[a-z0-9]{1,10}").matches(it) }.orEmpty().ifEmpty { "bin" }
        learn(name, hash)
        return name
    }
    @Synchronized fun missingFiles(): List<String> = names.values.distinct().filter { !file(it).exists() }

    // MARK: For the sync

    private fun save(b: Book) = db.insertWithOnConflict("books", null, ContentValues().apply { put("id", b.id); put("born", b.born); put("cursor", b.cursor); put("title", b.title) }, SQLiteDatabase.CONFLICT_REPLACE)
    @Synchronized fun synced(): List<Book> = books.values.filter { it.born > 0 }
    @Synchronized fun note(b: Book) { books[b.id] = b; save(b) }
    @Synchronized fun cursor(id: String, at: Long) { books[id]?.let { note(Book(id, it.born, at, title(id).ifEmpty { it.title })) } }
    /** Everything of this notebook is new for the server. */
    @Synchronized fun link(id: String, born: Long) {
        note(Book(id, born, 0, title(id)))
        db.execSQL("update entries set base=null, changed=1, rev=0 where book=? and body is not null", arrayOf(id))
        for (e in entries.values.filter { it.book == id }) entries[e.id] = Entry(e.id, e.book, e.kind, 0, true, e.gone, e.meta)
        hear()
    }
    /** One entry from the server. Own changes always survive. True if a copy was needed. */
    @Synchronized fun take(book: String, id: String, kind: String, rev: Long, body: JSONObject?, files: JSONArray): Boolean {
        for (f in files.objects()) learn(f.getString("name"), f.getString("hash"))
        while (true) {
            flush()
            val l = live?.takeIf { it.id == id }
            val shown = l?.page
            val old = entries[id]
            if (old != null && old.book != book && body == null) return false
            if (old != null && old.book == book && rev <= old.rev) return false
            if (l != null && shown !== l.saved) {
                if (old == null || old.gone || old.kind != "page") live = null
                continue
            }
            var next = body
            var copy: JSONObject? = null
            if (old != null && old.book != book) {
                if (old.changed && kind == "page") copy = blob("entries", "body", id)?.takeUnless { same(it, body) }
            } else if (old?.changed == true) {
                val mine = blob("entries", "body", id)
                val before = blob("entries", "base", id)
                // Deleted there, but changed here: it stays.
                if (mine != null && body == null) next = mine
                else if (mine != null && body != null) {
                    if (body.optInt("v", 1) > 2) copy = mine
                    else combine(before, mine, body, kind).let { next = it.body; if (it.clash) copy = mine }
                } else if (body != null && same(before, body)) next = null
            }
            if (next == null && kind == "node" && old?.gone == false) {
                val t = tree(book)
                if (t.pages(id).isNotEmpty() || t.children(id).isNotEmpty()) next = old.meta
            }
            // The page is on the screen. Whatever was drawn in this moment goes into the next attempt.
            if (l != null) {
                val page = next?.let(::Page)
                if (page == null) { if (l.page !== shown) continue; live = null }
                else { if (!l.ref.compareAndSet(shown, page)) continue; l.saved = page }
            }
            val changed = !same(next, body)
            val meta = meta(kind, next)
            db.insertWithOnConflict("entries", null, ContentValues().apply {
                put("id", id); put("book", book); put("kind", kind); put("rev", rev); put("changed", if (changed) 1 else 0); put("meta", meta.toString()); put("files", files.toString())
                if (next == null) putNull("body") else put("body", zip(next.toString()))
                if (changed && body != null) put("base", zip(body.toString())) else putNull("base")
            }, SQLiteDatabase.CONFLICT_REPLACE)
            entries[id] = Entry(id, book, kind, rev, changed, next == null, meta)
            copy?.takeIf { kind == "page" }?.let { c ->
                val other = newID()
                set(book, other.low(), "page", c.with { put("page", c.getJSONObject("page").with {
                    if (old?.book != book) { put("node", body?.obj("page")?.text("node") ?: book.up()); remove("parent") }
                    remove("assignment"); remove("course"); put("id", other); put("name", optString("name") + " · Stand vom Android-Gerät") }) })
            }
            trees.clear()
            return copy != null && kind == "page"
        }
    }
    class Out(val id: String, val kind: String, val rev: Long, val body: JSONObject?)
    @Synchronized fun outgoing(book: String): List<Entry> { flush(); return entries.values.filter { it.book == book && it.changed && !(it.gone && it.rev == 0L) }.sortedBy { if (it.gone) 4 else listOf("node", "card", "page", "order").indexOf(it.kind) } }
    @Synchronized fun out(e: Entry): Out? = entries[e.id]?.takeIf { it.changed }?.let { Out(it.id, it.kind, it.rev, blob("entries", "body", it.id)) }
    /** The server has it. What was written since then stays marked. */
    @Synchronized fun sent(o: Out, rev: Long) {
        val e = entries[o.id] ?: return
        val now = blob("entries", "body", o.id)
        val still = !same(now, o.body)
        db.update("entries", ContentValues().apply {
            put("rev", rev)
            put("changed", if (still) 1 else 0)
            if (still && o.body != null) put("base", zip(o.body.toString())) else putNull("base")
        }, "id=?", arrayOf(o.id))
        entries[o.id] = Entry(e.id, e.book, e.kind, rev, still, e.gone, e.meta)
    }
    /** The notebook is no longer synced. It stays on this device. */
    @Synchronized fun unlink(id: String) {
        val b = books[id] ?: return
        if (entries[id]?.gone != false) drop(id) else note(Book(id, 0, 0, b.title))
        hear()
    }
    private fun drop(id: String) {
        db.delete("books", "id=?", arrayOf(id))
        db.delete("entries", "book=?", arrayOf(id))
        books.remove(id)
        entries.values.removeAll { it.book == id }
        if (live != null && entries[live!!.id] == null) live = null
    }
    /** After signing out only the notebooks of this device are left. */
    @Synchronized fun leave() {
        synchronized(live ?: this) {
            flush()
            if (unsaved()) throw java.io.IOException("Es ist noch nicht alles abgeglichen. Bitte mit Verbindung erneut abmelden.")
            synced().forEach { drop(it.id) }
        }
        clean()
        hear()
    }
    /** Files that no page, no copy in the archive and no name uses any more. */
    @Synchronized private fun clean() {
        val used = HashSet<String>()
        for (e in entries.values.filter { it.kind == "page" && !it.gone }) blob("entries", "body", e.id)?.let { used += Page(it).media }
        for (t in archive()) blob("trash", "body", t.id)?.optJSONArray("entries")?.objects()?.filter { it.optString("kind") == "page" }?.forEach { used += Page(it.getJSONObject("body")).media }
        for (t in kept("Vorlage", null) + kept("Version", null)) blob("kept", "body", t.id)?.let { used += Page(it).media }
        for (n in names.keys.filter { it !in used }) { names.remove(n); db.delete("names", "name=?", arrayOf(n)) }
        val keep = names.values.toSet()
        media.listFiles()?.filter { it.name !in keep }?.forEach { it.delete() }
    }
    @Synchronized fun told() = hear()

    companion object { val palette = listOf("6852C9", "167C78", "BC4D65", "346DB8", "A0621B", "7B4598", "34734C", "3B6582") }
}

/** Folders, sections and pages of a notebook in their order. Subpages follow their page. */
class Tree(val book: String, list: List<Entry>) {
    class Node(val id: String, val parent: String, val kind: String, val title: String)
    val nodes: Map<String, Node>
    private val inside: Map<String, List<String>>
    private val sheets: Map<String, List<String>>
    /** The page a subpage belongs to. */
    val above = HashMap<String, String>()
    val order: List<String>

    init {
        val rank = list.firstOrNull { it.kind == "order" }?.meta?.optJSONArray("order")?.strings().orEmpty().withIndex().associate { it.value.low() to it.index }
        val raw = list.filter { it.kind == "node" && it.meta.obj("node") != null }.associate { e -> e.meta.obj("node")!!.let { e.id to Node(e.id, if (e.id == book) "" else it.text("parent")?.low() ?: "", it.text("kind") ?: "Ordner", it.text("title") ?: "") } }
        // Missing parents and rings lead to the notebook itself.
        nodes = raw.mapValues { (id, n) ->
            if (id == book) return@mapValues n
            val seen = mutableSetOf(id)
            var p = n.parent
            while (p != book && p in raw && seen.add(p)) p = raw.getValue(p).parent
            if (p == book && n.parent.let { it == book || it in raw }) n else Node(id, book, n.kind, n.title)
        }
        fun at(id: String) = rank[id] ?: Int.MAX_VALUE
        inside = nodes.values.filter { it.id != book }.sortedBy { at(it.id) }.groupBy({ it.parent }, { it.id })
        val pages = list.filter { it.kind == "page" }.associateBy { it.id }
        sheets = pages.values.sortedBy { at(it.id) }.groupBy({ e -> e.meta.text("node")?.low()?.takeIf { it in nodes } ?: book }, { it.id }).mapValues { (_, l) ->
            fun up(id: String) = pages[id]!!.meta.text("parent")?.low()?.takeIf { it != id && it in l && pages[id]!!.meta.isNull("course") && pages[it]!!.meta.isNull("course") }
            val below = l.filter { up(it) != null }.groupBy { up(it)!! }
            if (below.isEmpty()) return@mapValues l
            val out = LinkedHashSet<String>()
            fun add(id: String) { if (out.add(id)) for (x in below[id].orEmpty()) if (x !in out) { above[x] = id; add(x) } }
            l.filter { up(it) == null }.forEach(::add)
            l.forEach(::add)
            out.toList()
        }
        val all = if (book in nodes) branch(book) else emptyList()
        order = all + all.flatMap(::pages)
    }
    fun children(id: String) = inside[id].orEmpty()
    fun pages(id: String) = sheets[id].orEmpty()
    fun branch(id: String): List<String> = listOf(id) + children(id).flatMap(::branch)
    fun all() = branch(book).flatMap(::pages)
    fun home(page: String) = sheets.entries.firstOrNull { page in it.value }?.key ?: book
    fun parent(id: String) = nodes[id]?.parent ?: ""
    fun level(id: String) = generateSequence(above[id]) { above[it] }.count()
    fun chain(id: String) = generateSequence(nodes[id]) { nodes[it.parent] }.map { it.id }.toList()
}

/** New pages look like those of the Mac app. */
object Sheets {
    fun date(): String = java.time.LocalDate.now().format(java.time.format.DateTimeFormatter.ofPattern("EEEE, d. MMMM yyyy", java.util.Locale.GERMAN))
    fun make(node: String, name: String?, paper: String = "Endlos", grid: String = "Punkte"): Page {
        val width = papers[paper]?.let { it.x - 80 } ?: 700.0
        val items = listOf(
            Item.make("Text", Box(40.0, 30.0, width, 17.0), Ink.base().put("width", 12)) { put("role", "title").put("bold", true).put("textWidth", width).put("value", name ?: "") },
            Item.make("Text", Box(40.0, 55.0, minOf(width, 240.0), 11.0), Ink.base().put("width", 9).put("color", "5F6875")) { put("role", "date").put("value", date()) },
        )
        return Page(JSONObject().put("v", 1).put("page", JSONObject().put("id", newID()).put("book", "").put("name", name ?: date()).put("node", node.up()).put("paper", paper).put("grid", grid))).with(items)
    }
    /** The title on the sheet follows the name, the date moves out of the way of a long one. */
    fun renamed(p: Page, name: String): Page {
        val title = p.items.firstOrNull { it.role == "title" }
        val next = p.edit { put("name", name) }
        if (title == null || title.value == name) return next
        return next.with(below(p.items.map { if (it === title) Texts.fitted(it.edit { remove("rich"); put("value", name) }) else it }))
    }
    fun below(items: List<Item>): List<Item> {
        val t = items.firstOrNull { it.role == "title" } ?: return items
        return items.map { d -> if (d.role == "date" && d.box.y < t.box.b + 8 && d.box.b > t.box.y) d.boxed(Box(d.box.x, t.box.b + 8, d.box.w, d.box.h)) else d }
    }
}
