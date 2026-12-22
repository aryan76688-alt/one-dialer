package com.syedarhamraza.dialer.telecom

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import com.syedarhamraza.dialer.AppLanguage
import com.syedarhamraza.dialer.R

/**
 * Posts a scheduled callback reminder notification with a direct Call action.
 */
class CallbackReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val number = intent.getStringExtra(EXTRA_NUMBER).orEmpty()
        if (number.isBlank()) return
        val name = intent.getStringExtra(EXTRA_NAME)?.takeIf { it.isNotBlank() } ?: number
        CallbackReminders.showNotification(context, number, name)
    }

    companion object {
        const val EXTRA_NUMBER = "number"
        const val EXTRA_NAME = "name"
    }
}

object CallbackReminders {
    private const val CHANNEL = "callback_reminders"

    fun schedule(context: Context, number: String, name: String?, delayMinutes: Int): Boolean {
        if (number.isBlank() || delayMinutes <= 0) return false
        val app = context.applicationContext
        val alarms = app.getSystemService(AlarmManager::class.java) ?: return false
        val code = number.hashCode()
        val intent = Intent(app, CallbackReminderReceiver::class.java)
            .putExtra(CallbackReminderReceiver.EXTRA_NUMBER, number)
            .putExtra(CallbackReminderReceiver.EXTRA_NAME, name)
        val pending = PendingIntent.getBroadcast(
            app,
            code,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val triggerAt = System.currentTimeMillis() + delayMinutes * 60_000L
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
        return true
    }

    fun showNotification(context: Context, number: String, displayName: String) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val res = AppLanguage.localized(context).resources
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL,
                res.getString(R.string.channel_missed),
                NotificationManager.IMPORTANCE_HIGH,
            ),
        )
        val callIntent = PendingIntent.getActivity(
            context,
            number.hashCode(),
            Intent(Intent.ACTION_CALL, Uri.fromParts("tel", number, null))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val dialIntent = PendingIntent.getActivity(
            context,
            number.hashCode() + 1,
            Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", number, null))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_call)
            .setColor(0xFF24B232.toInt())
            .setContentTitle(res.getString(R.string.call_back))
            .setContentText(displayName)
            .setCategory(Notification.CATEGORY_REMINDER)
            .setContentIntent(dialIntent)
            .setAutoCancel(true)
            .addAction(
                Notification.Action.Builder(null, res.getString(R.string.call_back), callIntent).build(),
            )
            .build()
        manager.notify(3000 + (number.hashCode() and 0x7FFF), notification)
    }
}
