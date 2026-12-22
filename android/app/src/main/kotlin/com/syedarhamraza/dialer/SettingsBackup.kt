package com.syedarhamraza.dialer

import android.content.Context
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.security.SecureRandom
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

/**
 * Settings › Export / Import settings: a zip of the app's settings (Flutter's preferences, the
 * native ones the call screen and screening service read) and the call background photos.
 * Supports optional AES-256-GCM passphrase encryption (`ODBK1` envelope).
 */
object SettingsBackup {
    private const val MARKER = "one-dialer-settings"
    private const val VERSION = "1"
    private val ENCRYPTED_MAGIC = byteArrayOf('O'.code.toByte(), 'D'.code.toByte(), 'B'.code.toByte(), 'K'.code.toByte(), '1'.code.toByte())
    private const val SALT_BYTES = 16
    private const val IV_BYTES = 12
    private const val PBKDF2_ITERS = 65536

    @Volatile
    var pendingPassphrase: String? = null

    fun consumePendingPassphrase(): String? = pendingPassphrase.also { pendingPassphrase = null }

    // Settings only: not device_tier (this phone's GPU) or blocked_pending (this phone's call log).
    private val PREFS = setOf("app_language", "call_settings", "blocking", "quick_replies")
    private const val DATASTORE = "datastore/FlutterSharedPreferences.preferences_pb"
    private const val BACKGROUNDS = "call_bg"
    private const val MAX_BYTES = 64L shl 20

    fun export(context: Context, out: OutputStream, passphrase: String? = null) {
        val raw = ByteArrayOutputStream()
        ZipOutputStream(raw).use { zip ->
            zip.putNextEntry(ZipEntry(MARKER))
            zip.write(VERSION.toByteArray())
            zip.closeEntry()
            for ((name, file) in sources(context)) {
                if (!file.isFile) continue
                zip.putNextEntry(ZipEntry(name))
                file.inputStream().use { it.copyTo(zip) }
                zip.closeEntry()
            }
        }
        val plain = raw.toByteArray()
        if (passphrase.isNullOrEmpty()) {
            out.write(plain)
        } else {
            out.write(encryptBytes(plain, passphrase))
        }
    }

    /** Encrypts arbitrary backup bytes into an `ODBK1` AES-256-GCM payload. */
    fun encryptBytes(plain: ByteArray, passphrase: String): ByteArray {
        val rng = SecureRandom()
        val salt = ByteArray(SALT_BYTES).also(rng::nextBytes)
        val iv = ByteArray(IV_BYTES).also(rng::nextBytes)
        val key = deriveKey(passphrase, salt)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply {
            init(Cipher.ENCRYPT_MODE, key, GCMParameterSpec(128, iv))
        }
        val encrypted = cipher.doFinal(plain)
        return ByteArrayOutputStream(ENCRYPTED_MAGIC.size + SALT_BYTES + IV_BYTES + encrypted.size).apply {
            write(ENCRYPTED_MAGIC)
            write(salt)
            write(iv)
            write(encrypted)
        }.toByteArray()
    }

    /** Decrypts an `ODBK1` payload; returns null on wrong passphrase or malformed header. */
    fun decryptBytes(payload: ByteArray, passphrase: String): ByteArray? {
        val header = ENCRYPTED_MAGIC.size + SALT_BYTES + IV_BYTES
        if (!isEncrypted(payload) || payload.size <= header) return null
        val salt = payload.copyOfRange(ENCRYPTED_MAGIC.size, ENCRYPTED_MAGIC.size + SALT_BYTES)
        val iv = payload.copyOfRange(ENCRYPTED_MAGIC.size + SALT_BYTES, header)
        val ciphertext = payload.copyOfRange(header, payload.size)
        return runCatching {
            val key = deriveKey(passphrase, salt)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply {
                init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv))
            }
            cipher.doFinal(ciphertext)
        }.getOrNull()
    }

    fun isEncrypted(payload: ByteArray): Boolean =
        payload.size >= ENCRYPTED_MAGIC.size &&
            payload.copyOfRange(0, ENCRYPTED_MAGIC.size).contentEquals(ENCRYPTED_MAGIC)

    private fun deriveKey(passphrase: String, salt: ByteArray): SecretKeySpec {
        val spec = PBEKeySpec(passphrase.toCharArray(), salt, PBKDF2_ITERS, 256)
        val bytes = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded
        return SecretKeySpec(bytes, "AES")
    }

    /**
     * Replaces the settings with [input]'s, read in full first. False (nothing changed) when it
     * isn't a settings file or the passphrase is missing/incorrect.
     */
    fun import(context: Context, input: InputStream, passphrase: String? = null): Boolean {
        val bytes = input.readBytes()
        val zipBytes = if (isEncrypted(bytes)) {
            if (passphrase.isNullOrEmpty()) return false
            decryptBytes(bytes, passphrase) ?: return false
        } else {
            bytes
        }
        val stage = File(context.cacheDir, "settings-import").apply { deleteRecursively(); mkdirs() }
        try {
            var marker = false
            var total = 0L
            val buffer = ByteArray(8192)
            ZipInputStream(ByteArrayInputStream(zipBytes)).use { zip ->
                while (true) {
                    val entry = zip.nextEntry ?: break
                    if (entry.isDirectory) continue
                    if (entry.name == MARKER) {
                        marker = true
                        continue
                    }
                    val target = targetOf(entry.name) ?: continue
                    val file = File(stage, target).apply { parentFile!!.mkdirs() }
                    file.outputStream().use { out ->
                        while (true) {
                            val n = zip.read(buffer)
                            if (n < 0) break
                            total += n
                            if (total > MAX_BYTES) throw IOException("settings file too large")
                            out.write(buffer, 0, n)
                        }
                    }
                }
            }
            if (!marker) return false
            for ((_, file) in sources(context)) file.delete()
            File(context.filesDir, BACKGROUNDS).deleteRecursively()
            stage.walkTopDown().filter { it.isFile }.forEach {
                it.copyTo(destination(context, it.relativeTo(stage).invariantSeparatorsPath), overwrite = true)
            }
            return true
        } finally {
            stage.deleteRecursively()
        }
    }

    /**
     * Where a zip entry goes ("files/..." or "shared_prefs/..."), or null for anything that isn't
     * ours: a name can never reach outside these files.
     */
    fun targetOf(name: String): String? {
        if (name == DATASTORE) return "files/$DATASTORE"
        val pref = name.removePrefix("shared_prefs/").removeSuffix(".xml")
        if (name == "shared_prefs/$pref.xml" && pref in PREFS) return name
        val photo = name.removePrefix("$BACKGROUNDS/")
        if (name.startsWith("$BACKGROUNDS/") && photo.matches(Regex("[A-Za-z0-9_-]+(\\.[A-Za-z0-9]+)?"))) {
            return "files/$BACKGROUNDS/$photo"
        }
        return null
    }

    private fun sources(context: Context): List<Pair<String, File>> {
        val prefs = File(context.applicationInfo.dataDir, "shared_prefs")
        val photos = File(context.filesDir, BACKGROUNDS).listFiles().orEmpty()
        return PREFS.map { "shared_prefs/$it.xml" to File(prefs, "$it.xml") } +
            (DATASTORE to File(context.filesDir, DATASTORE)) +
            photos.map { "$BACKGROUNDS/${it.name}" to it }
    }

    private fun destination(context: Context, target: String): File =
        if (target.startsWith("files/")) File(context.filesDir, target.removePrefix("files/"))
        else File(context.applicationInfo.dataDir, target)
}
