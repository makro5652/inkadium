package de.inkadium.app

import android.content.Context
import android.net.Uri
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyStore
import java.util.Locale
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class ServerError(val status: Int, message: String) : IOException(message)

interface Safe { fun close(text: String): String; fun open(text: String): String? }
/** Encrypts the access of this device with a key that never leaves the secure hardware. */
object Vault : Safe {
    private const val NAME = "inkadium-zugang"
    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(NAME, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(NAME, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT).setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
            generateKey()
        }
    }
    override fun close(text: String): String = Cipher.getInstance("AES/GCM/NoPadding").run {
        init(Cipher.ENCRYPT_MODE, key())
        Base64.encodeToString(iv + doFinal(text.toByteArray()), Base64.NO_WRAP)
    }
    override fun open(text: String): String? = runCatching {
        val data = Base64.decode(text, Base64.NO_WRAP)
        Cipher.getInstance("AES/GCM/NoPadding").run {
            init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, data, 0, 12))
            String(doFinal(data, 12, data.size - 12))
        }
    }.getOrNull()
}

/** The account on the server. Passwords are never stored, only the access of this device. */
class Api(context: Context, private val safe: Safe = Vault) {
    private val store = context.getSharedPreferences("konto", Context.MODE_PRIVATE)
    @Volatile private var session: String? = null
    @Volatile private var token: String? = store.getString("zugang", null)?.let(safe::open)

    val server: String get() = store.getString("server", null) ?: HOME
    val user: String? get() = store.getString("nutzer", null)
    val name: String get() = store.getString("name", null) ?: ""
    /** "student" for pupils. Known after the first contact with the server. */
    val role: String? get() = store.getString("rolle", null)
    val signedIn get() = user != null && token != null

    /** Signs in and links this device, so that no password is needed again. */
    fun signIn(address: String, login: String, password: String): String {
        val origin = origin(address) ?: throw ServerError(400, "Bitte eine vollständige Serveradresse eintragen, zum Beispiel https://kurse.example.org.")
        session = null
        val me = send(origin, JSONObject().put("op", "login").put("api", 2).put("login", login.trim()).put("password", password))
        val person = me.getJSONObject("user")
        if (person.optBoolean("reset")) throw ServerError(403, "Bitte zuerst das Startpasswort ändern: im Browser unter $origin anmelden.")
        val access = send(origin, JSONObject().put("op", "linkDevice").put("api", 2).put("name", "${Build.MANUFACTURER} ${Build.MODEL}".trim().take(70).ifEmpty { "Android" })).let {
            store.edit().putString("geraet", it.getString("id")).apply()
            it.getString("token")
        }
        token = access
        store.edit().putString("server", origin).putString("nutzer", person.getString("id")).putString("name", person.optString("name")).putString("rolle", person.optString("role")).putString("zugang", safe.close(access)).apply()
        return person.getString("id")
    }
    fun signOut() {
        // Without a connection the access ends on this device only.
        runCatching {
            val id = store.getString("geraet", null)
            if (id != null) call("unlinkDevice") { put("id", id) }
            call("logout")
        }
        forget()
    }
    private fun forget() {
        token = null
        session = null
        store.edit().remove("nutzer").remove("name").remove("zugang").remove("geraet").remove("rolle").apply()
    }

    fun call(op: String, more: JSONObject.() -> Unit = {}): JSONObject = again { send(server, JSONObject().put("op", op).put("api", 2).apply(more)) }
    /** The session ends after twelve hours. Then the access of the device opens a new one. */
    private fun <T> again(work: () -> T): T {
        if (session == null) resume()
        return try { work() } catch (e: ServerError) { if (e.status != 401) throw e; resume(); work() }
    }
    private fun resume() {
        val access = token ?: throw ServerError(401, "Bitte anmelden.")
        try {
            send(server, JSONObject().put("op", "resume").put("api", 2).put("token", access)).obj("user")?.text("role")?.let { store.edit().putString("rolle", it).apply() }
        } catch (e: ServerError) {
            throw if (e.status == 401) ServerError(401, "Der Zugang dieses Geräts wurde beendet. Bitte neu anmelden.") else e
        }
    }

    private fun open(origin: String, path: String, method: String) = (URL(origin + path).openConnection() as HttpURLConnection).apply {
        requestMethod = method
        connectTimeout = 12000
        readTimeout = 60000
        // A redirect must never carry the access to another address.
        instanceFollowRedirects = false
        setRequestProperty("X-Inkadium", "1")
        session?.let { setRequestProperty("Cookie", "nw=$it") }
    }
    private fun failure(c: HttpURLConnection): ServerError {
        val text = runCatching { c.errorStream?.use { String(it.readBytes()) } }.getOrNull()
        val said = runCatching { JSONObject(text ?: "").text("error") }.getOrNull()
        return ServerError(c.responseCode, said ?: "Der Server antwortet gerade nicht (${c.responseCode}).")
    }
    private fun send(origin: String, data: JSONObject): JSONObject {
        val c = open(origin, "/api", "POST")
        try {
            c.setRequestProperty("Content-Type", "application/json")
            c.doOutput = true
            val bytes = data.toString().toByteArray()
            c.setFixedLengthStreamingMode(bytes.size)
            c.outputStream.use { it.write(bytes) }
            if (c.responseCode != 200) throw failure(c)
            c.headerFields.filterKeys { it.equals("Set-Cookie", true) }.values.flatten().firstNotNullOfOrNull { Regex("^nw=([0-9a-f]{64})").find(it) }?.let { session = it.groupValues[1] }
            return runCatching { JSONObject(String(c.inputStream.use(InputStream::readBytes))) }.getOrElse { throw ServerError(502, "Unter dieser Adresse antwortet kein Inkadium-Server.") }
        } finally {
            c.disconnect()
        }
    }
    fun download(hash: String, to: File) = again {
        val c = open(server, "/blob?hash=${Uri.encode(hash)}", "GET")
        try {
            if (c.responseCode != 200) throw failure(c)
            c.inputStream.use { i -> to.outputStream().use(i::copyTo) }
        } finally {
            c.disconnect()
        }
    }
    fun upload(hash: String, file: File, from: Long, chunk: Int) {
        val size = file.length()
        var offset = from
        file.inputStream().use { source ->
            source.channel.position(offset)
            do {
                val part = ByteArray(minOf(chunk.toLong(), size - offset).toInt())
                java.io.DataInputStream(source).readFully(part)
                again {
                    val c = open(server, "/blob?hash=$hash&offset=$offset&size=$size", "POST")
                    try {
                        c.doOutput = true
                        c.setFixedLengthStreamingMode(part.size)
                        c.outputStream.use { it.write(part) }
                        if (c.responseCode != 200) throw failure(c)
                    } finally {
                        c.disconnect()
                    }
                }
                offset += part.size
            } while (offset < size)
        }
    }

    companion object {
        const val HOME = "https://inkadium.de"
        /** "schule.de/app/" becomes "https://schule.de". Null if it is no secure address. */
        fun origin(text: String): String? {
            val t = text.trim()
            val u = Uri.parse(if ("://" in t) t else "https://$t")
            val host = u.host?.lowercase(Locale.ROOT) ?: return null
            val test = BuildConfig.DEBUG && u.scheme == "http" && host in setOf("127.0.0.1", "localhost", "10.0.2.2")
            if (u.scheme != "https" && !test || u.userInfo != null || !Regex("[a-z0-9.-]+").matches(host)) return null
            return "${u.scheme}://$host" + if (u.port > 0 && u.port != 443) ":${u.port}" else ""
        }
    }
}
