package com.syedarhamraza.dialer.telecom

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.ContactsContract.PhoneLookup
import android.telecom.Call
import android.telecom.CallScreeningService
import android.telecom.TelecomManager

/**
 * Bound by Telecom for incoming calls while we're the default dialer. Numbers on Android's
 * block list are already rejected by Telecom before this runs; this adds the
 * "private/unknown callers", "callers not in contacts" and prefix rules from [BlockingPrefs],
 * with the allowlist letting its numbers past them.
 */
class DialerScreeningService : CallScreeningService() {

    override fun onScreenCall(details: Call.Details) {
        NumberKey.attach(this)
        val incoming = details.callDirection == Call.Details.DIRECTION_INCOMING
        val number = details.handle?.schemeSpecificPart.orEmpty()
        val settings = BlockingPrefs.read(this)
        val hiddenNumber = details.handlePresentation != TelecomManager.PRESENTATION_ALLOWED || number.isBlank()
        val isBurst = if (incoming && !hiddenNumber && settings.burstAllow) {
            CallBurstTracker.recordAndIsBurst(this, number)
        } else {
            false
        }
        val cal = java.util.Calendar.getInstance()
        val minuteOfDay = cal.get(java.util.Calendar.HOUR_OF_DAY) * 60 + cal.get(java.util.Calendar.MINUTE)
        // A failed contacts lookup lets the call through: without an answer Telecom holds the
        // call back for its 5 s timeout before it rings.
        val decision = if (!incoming) {
            ScreeningDecision.ALLOW
        } else {
            runCatching {
                BlockRules.evaluate(
                    hiddenNumber = hiddenNumber,
                    number = number,
                    isContact = { isContact(number) },
                    isVip = { VipRing.isNumberVip(this, number) },
                    isBurst = isBurst,
                    minuteOfDay = minuteOfDay,
                    settings = settings,
                )
            }.getOrDefault(ScreeningDecision.ALLOW)
        }
        val block = decision == ScreeningDecision.BLOCK
        val response = CallResponse.Builder()
        if (decision == ScreeningDecision.BLOCK) {
            response.setDisallowCall(true).setRejectCall(true).setSkipNotification(true)
            // Some ROMs (this vivo included) log screened calls as *missed*; remember this one
            // so CallLogSource re-labels Telecom's entry as blocked.
            CallLogSource.rememberBlocked(this, number)
        } else if (decision == ScreeningDecision.SILENCE) {
            response.setSilenceCall(true)
        }
        respondToCall(details, response.build())
        CallOpenTrace.screened = android.os.SystemClock.uptimeMillis()
        // Telecom rings right after this: start on the caller's photo for the ringing notification.
        if (incoming && decision == ScreeningDecision.ALLOW) CallNotifications.prefetchPhoto(this, number)
        // Telecom rings once screening answers; a VIP's ringer goes up before that.
        if (incoming && decision == ScreeningDecision.ALLOW) runCatching { VipRing.onIncoming(this, number) }
        // Telecom writes the log entry just after; fix it then too (also done on every read).
        val app = applicationContext
        android.os.Handler(mainLooper).postDelayed({ Thread { CallLogSource.fixBlocked(app) }.start() }, 3_000)
    }

    private fun isContact(number: String): Boolean {
        if (number.isBlank()) return false
        if (checkSelfPermission(Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) return true
        val uri = Uri.withAppendedPath(PhoneLookup.CONTENT_FILTER_URI, Uri.encode(number))
        return contentResolver.query(uri, arrayOf(PhoneLookup._ID), null, null, null)?.use { it.count > 0 } ?: false
    }
}

enum class ScreeningDecision { ALLOW, BLOCK, SILENCE }

/** Tracks recent unknown/incoming calls in plain prefs to detect repeated urgent bursts (2 in 3m). */
object CallBurstTracker {
    private const val FILE = "blocking_burst"
    const val WINDOW_MS = 180_000L

    fun recordAndIsBurst(context: Context, number: String, nowMs: Long = System.currentTimeMillis()): Boolean {
        val key = BlockRules.numberKey(number).ifEmpty { BlockRules.prefixForm(number) }
        if (key.isEmpty()) return false
        val prefs = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        val prev = prefs.getLong(key, 0L)
        val burst = prev > 0L && nowMs - prev in 0..WINDOW_MS
        val edit = prefs.edit().putLong(key, nowMs)
        if (prefs.all.size > 40) {
            for ((k, v) in prefs.all) {
                if (k != key && (v as? Long ?: 0L) < nowMs - WINDOW_MS) edit.remove(k)
            }
        }
        edit.apply()
        return burst
    }
}

/**
 * The blocking toggles, prefixes, allowlist and smart screening rules, in plain SharedPreferences
 * so the screening service can read them without Flutter.
 */
data class BlockingSettings(
    val blockHidden: Boolean = false,
    val blockNonContacts: Boolean = false,
    val prefixes: Set<String> = emptySet(),
    val allowed: Set<String> = emptySet(),
    val burstAllow: Boolean = false,
    val quietEnabled: Boolean = false,
    val quietStartMinutes: Int = 23 * 60,
    val quietEndMinutes: Int = 7 * 60,
    val quietAllowVips: Boolean = true,
)

object BlockingPrefs {
    private const val FILE = "blocking"

    fun read(context: Context): BlockingSettings {
        val prefs = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        return BlockingSettings(
            blockHidden = prefs.getBoolean("blockHidden", false),
            blockNonContacts = prefs.getBoolean("blockNonContacts", false),
            prefixes = prefs.getStringSet("prefixes", null).orEmpty().toSet(),
            allowed = prefs.getStringSet("allowed", null).orEmpty().toSet(),
            burstAllow = prefs.getBoolean("burstAllow", false),
            quietEnabled = prefs.getBoolean("quietEnabled", false),
            quietStartMinutes = prefs.getInt("quietStartMinutes", 23 * 60),
            quietEndMinutes = prefs.getInt("quietEndMinutes", 7 * 60),
            quietAllowVips = prefs.getBoolean("quietAllowVips", true),
        )
    }

    fun write(context: Context, settings: BlockingSettings) {
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit()
            .putBoolean("blockHidden", settings.blockHidden)
            .putBoolean("blockNonContacts", settings.blockNonContacts)
            .putStringSet("prefixes", settings.prefixes)
            .putStringSet("allowed", settings.allowed)
            .putBoolean("burstAllow", settings.burstAllow)
            .putBoolean("quietEnabled", settings.quietEnabled)
            .putInt("quietStartMinutes", settings.quietStartMinutes)
            .putInt("quietEndMinutes", settings.quietEndMinutes)
            .putBoolean("quietAllowVips", settings.quietAllowVips)
            .apply()
    }
}

object BlockRules {
    /** As Dart's `numberKey`: "0300 1234567" and "+92 300 1234567" match ([NumberKey]). */
    fun numberKey(number: String): String = NumberKey.of(number)

    /** Digits with a leading + kept, the form prefixes are typed and compared in. */
    fun prefixForm(number: String): String {
        val digits = number.filter { it.isDigit() }
        return if (number.trimStart().startsWith("+")) "+$digits" else digits
    }

    /** Matches plain prefixes (`+92300`), wildcards (`+1800*`, `14?`), or `regex:<expr>`. */
    fun matchesPattern(numberForm: String, rawPattern: String): Boolean {
        val pattern = rawPattern.trim()
        if (pattern.isEmpty() || numberForm.isEmpty()) return false
        if (pattern.startsWith("regex:", ignoreCase = true)) {
            val expr = pattern.substring(6).trim()
            if (expr.isEmpty()) return false
            return runCatching { Regex(expr).containsMatchIn(numberForm) }.getOrDefault(false)
        }
        if ('*' in pattern || '?' in pattern) {
            val sb = StringBuilder("^")
            for (ch in pattern) {
                when (ch) {
                    '*' -> sb.append(".*")
                    '?' -> sb.append('.')
                    '+' -> sb.append("\\+")
                    in '0'..'9' -> sb.append(ch)
                }
            }
            return runCatching { Regex(sb.toString()).matches(numberForm) }.getOrDefault(false)
        }
        val normalized = prefixForm(pattern)
        return normalized.isNotEmpty() && numberForm.startsWith(normalized)
    }

    /** Whether [minuteOfDay] (`0..1439`) falls in `[startMinute, endMinute)` with midnight wrap-around. */
    fun inQuietHours(minuteOfDay: Int, startMinute: Int, endMinute: Int): Boolean {
        if (startMinute == endMinute) return false
        return if (startMinute < endMinute) {
            minuteOfDay in startMinute until endMinute
        } else {
            minuteOfDay >= startMinute || minuteOfDay < endMinute
        }
    }

    /**
     * Full screening decision with support for wildcard/regex patterns, repeated-caller bursts
     * (allow when [isBurst] and [BlockingSettings.burstAllow]), and Time-of-Day Quiet Schedules.
     */
    fun evaluate(
        hiddenNumber: Boolean,
        number: String,
        isContact: () -> Boolean,
        isVip: () -> Boolean = { false },
        isBurst: Boolean = false,
        minuteOfDay: Int = 12 * 60,
        settings: BlockingSettings,
    ): ScreeningDecision {
        if (hiddenNumber) {
            if (settings.blockHidden || settings.blockNonContacts) return ScreeningDecision.BLOCK
            if (settings.quietEnabled && inQuietHours(minuteOfDay, settings.quietStartMinutes, settings.quietEndMinutes)) {
                return ScreeningDecision.SILENCE
            }
            return ScreeningDecision.ALLOW
        }
        val key = numberKey(number)
        if (key.isNotEmpty() && settings.allowed.any { numberKey(it) == key }) return ScreeningDecision.ALLOW
        val form = prefixForm(number)
        if (settings.prefixes.any { matchesPattern(form, it) }) return ScreeningDecision.BLOCK

        val contact = if (settings.blockNonContacts || (settings.quietEnabled && inQuietHours(minuteOfDay, settings.quietStartMinutes, settings.quietEndMinutes))) {
            isContact()
        } else {
            false
        }
        if (settings.blockNonContacts && !contact) {
            return if (settings.burstAllow && isBurst) ScreeningDecision.ALLOW else ScreeningDecision.BLOCK
        }
        if (settings.quietEnabled && inQuietHours(minuteOfDay, settings.quietStartMinutes, settings.quietEndMinutes)) {
            if (settings.quietAllowVips && isVip()) return ScreeningDecision.ALLOW
            if (contact) return ScreeningDecision.ALLOW
            if (settings.burstAllow && isBurst) return ScreeningDecision.ALLOW
            return ScreeningDecision.SILENCE
        }
        return ScreeningDecision.ALLOW
    }

    /** Backwards-compatible boolean wrapper returning true when [evaluate] blocks the call. */
    fun shouldBlock(
        hiddenNumber: Boolean,
        number: String,
        isContact: () -> Boolean,
        settings: BlockingSettings,
    ): Boolean = evaluate(
        hiddenNumber = hiddenNumber,
        number = number,
        isContact = isContact,
        settings = settings,
    ) == ScreeningDecision.BLOCK
}
