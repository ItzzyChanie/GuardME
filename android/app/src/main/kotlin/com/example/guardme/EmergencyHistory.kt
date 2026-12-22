package com.example.guardme

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.security.KeyStore
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

// One writer across the normal, tile and widget engines and the SMS receiver.
internal object EmergencyHistory {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var listener: MethodChannel? = null
    private var database: SQLiteDatabase? = null
    private val active = mutableSetOf<String>()
    private val key by lazy {
        val alias = "guardme.history.v1"
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        store.getKey(alias, null) as? SecretKey ?: KeyGenerator.getInstance("AES", "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes("GCM").setEncryptionPaddings("NoPadding").build())
            generateKey()
        }
    }

    private fun db(context: Context) = database ?: SQLiteDatabase.openOrCreateDatabase(
        context.noBackupFilesDir.resolve("events.db"), null
    ).also {
        it.execSQL("CREATE TABLE IF NOT EXISTS events (id TEXT PRIMARY KEY, data BLOB NOT NULL)")
        database = it
    }

    private fun decode(id: String, bytes: ByteArray): JSONObject {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, bytes, 0, 12))
        cipher.updateAAD(id.toByteArray())
        return JSONObject(String(cipher.doFinal(bytes, 12, bytes.size - 12), Charsets.UTF_8))
    }

    private fun update(context: Context, id: String, create: Boolean = false, change: (JSONObject) -> Unit) {
        val db = db(context)
        val row = db.rawQuery("SELECT data FROM events WHERE id=?", arrayOf(id)).use {
            if (it.moveToFirst()) decode(id, it.getBlob(0)) else null
        }
        // Only a new countdown may insert. Late reports cannot undo deletion.
        if (create == (row != null)) return
        val event = row ?: JSONObject().put("id", id).put("receipts", JSONObject())
        val before = event.toString()
        change(event)
        val json = event.toString()
        if (before == json) return
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key)
        cipher.updateAAD(id.toByteArray())
        db.execSQL("INSERT OR REPLACE INTO events VALUES (?,?)",
            arrayOf(id, cipher.iv + cipher.doFinal(json.toByteArray())))
        main.post { listener?.invokeMethod("changed", json) }
    }

    fun attach(host: SosHost, channel: MethodChannel) {
        val app = host.applicationContext
        val full = host is MainActivity
        if (full) listener = channel
        channel.setMethodCallHandler { call, result ->
            val args = call.arguments as? String
            worker.execute {
                try {
                    var response: Any? = null
                    when {
                        call.method == "record" -> {
                            val data = JSONObject(requireNotNull(args))
                            val id = data.getString("id")
                            val start = data.getString("state") == "countdown"
                            update(app, id, start) { event ->
                                data.keys().forEach { event.put(it, data.get(it)) }
                                if (data.getBoolean("active")) active.add(id) else active.remove(id)
                            }
                        }
                        full && call.method == "load" -> {
                            val rows = mutableListOf<String>()
                            db(app).rawQuery("SELECT id,data FROM events", null).use {
                                while (it.moveToNext()) {
                                    val id = it.getString(0)
                                    val event = decode(id, it.getBlob(1))
                                    if (id !in active) event.put("active", false)
                                    rows.add(event.toString())
                                }
                            }
                            response = rows
                        }
                        full && call.method == "delete" -> {
                            if (args == null) db(app).delete("events", null, null)
                            else db(app).delete("events", "id=?", arrayOf(args))
                            if (args == null) active.clear() else active.remove(args)
                            main.post { listener?.invokeMethod("deleted", args) }
                        }
                        else -> error("Unsupported request")
                    }
                    main.post { result.success(response) }
                } catch (_: Exception) {
                    main.post { listener?.invokeMethod("unavailable", null) }
                    main.post { result.error("storage", "History unavailable", null) }
                }
            }
        }
    }

    fun detach(channel: MethodChannel) {
        if (listener === channel) listener = null
        channel.setMethodCallHandler(null)
    }

    fun receipt(app: Context, id: String, slot: String, kind: String, code: Int?, finish: () -> Unit) {
        worker.execute {
            try {
                update(app, id) { event ->
                    val receipts = event.getJSONObject("receipts")
                    val row = receipts.optJSONObject(slot) ?: JSONObject()
                    val old = if (row.has(kind)) row.getInt(kind) else null
                    if (acceptReceipt(kind, old, code)) {
                        row.put(kind, code)
                        receipts.put(slot, row)
                    }
                    if (id !in active) event.put("active", false)
                }
            } catch (_: Exception) {
                main.post { listener?.invokeMethod("unavailable", null) }
            } finally {
                finish()
            }
        }
    }
}
