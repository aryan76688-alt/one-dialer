package com.syedarhamraza.dialer.widgets

import android.Manifest
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.ContactsContract
import android.view.View
import android.widget.RemoteViews
import com.syedarhamraza.dialer.MainActivity
import com.syedarhamraza.dialer.R

/** Home-screen favorite contacts quick-call widget for One Dialer. */
class FavoritesWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, buildViews(context))
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_REFRESH) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, FavoritesWidgetProvider::class.java))
            onUpdate(context, manager, ids)
        }
    }

    private data class FavEntry(val name: String, val number: String)

    private fun buildViews(context: Context): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_favorites)

        val refreshIntent = Intent(context, FavoritesWidgetProvider::class.java).setAction(ACTION_REFRESH)
        val refreshPending = PendingIntent.getBroadcast(
            context,
            200,
            refreshIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        views.setOnClickPendingIntent(R.id.widget_fav_refresh, refreshPending)

        val contacts = loadQuickContacts(context)
        val slotIds = intArrayOf(R.id.fav_slot_0, R.id.fav_slot_1, R.id.fav_slot_2, R.id.fav_slot_3)
        val badgeIds = intArrayOf(R.id.fav_badge_0, R.id.fav_badge_1, R.id.fav_badge_2, R.id.fav_badge_3)
        val nameIds = intArrayOf(R.id.fav_name_0, R.id.fav_name_1, R.id.fav_name_2, R.id.fav_name_3)

        if (contacts.isEmpty()) {
            views.setViewVisibility(R.id.widget_fav_empty, View.VISIBLE)
            views.setViewVisibility(R.id.widget_fav_row, View.GONE)
            val openPending = PendingIntent.getActivity(
                context,
                201,
                MainActivity.openTabIntent(context, "contacts"),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_fav_empty, openPending)
            return views
        }

        views.setViewVisibility(R.id.widget_fav_empty, View.GONE)
        views.setViewVisibility(R.id.widget_fav_row, View.VISIBLE)

        val canCall = context.checkSelfPermission(Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED
        for (i in slotIds.indices) {
            if (i >= contacts.size) {
                views.setViewVisibility(slotIds[i], View.GONE)
                continue
            }
            val entry = contacts[i]
            views.setViewVisibility(slotIds[i], View.VISIBLE)
            val initial = entry.name.trim().firstOrNull()?.uppercaseChar()?.toString() ?: "#"
            views.setTextViewText(badgeIds[i], initial)
            views.setTextViewText(nameIds[i], entry.name)

            val tapIntent = if (canCall) {
                Intent(Intent.ACTION_CALL, Uri.fromParts("tel", entry.number, null))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            } else {
                Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", entry.number, null))
                    .setPackage(context.packageName)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            val pending = PendingIntent.getActivity(
                context,
                210 + i,
                tapIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(slotIds[i], pending)
        }
        return views
    }

    private fun loadQuickContacts(context: Context): List<FavEntry> {
        if (context.checkSelfPermission(Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) {
            return emptyList()
        }
        val favorites = queryPhones(context, "${ContactsContract.CommonDataKinds.Phone.STARRED} = 1", 4)
        if (favorites.isNotEmpty()) return favorites
        return queryPhones(context, null, 4)
    }

    private fun queryPhones(context: Context, selection: String?, limit: Int): List<FavEntry> {
        val out = mutableListOf<FavEntry>()
        val seenIds = mutableSetOf<Long>()
        runCatching {
            context.contentResolver.query(
                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                arrayOf(
                    ContactsContract.CommonDataKinds.Phone.CONTACT_ID,
                    ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME_PRIMARY,
                    ContactsContract.CommonDataKinds.Phone.NUMBER,
                ),
                selection,
                null,
                "${ContactsContract.CommonDataKinds.Phone.TIMES_CONTACTED} DESC, ${ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME_PRIMARY} ASC",
            )?.use { cursor ->
                while (cursor.moveToNext() && out.size < limit) {
                    val contactId = cursor.getLong(0)
                    if (!seenIds.add(contactId)) continue
                    val name = cursor.getString(1)?.trim().orEmpty()
                    val number = cursor.getString(2)?.trim().orEmpty()
                    if (number.isNotEmpty()) {
                        out += FavEntry(name = name.ifEmpty { number }, number = number)
                    }
                }
            }
        }
        return out
    }

    companion object {
        const val ACTION_REFRESH = "com.syedarhamraza.dialer.widgets.REFRESH_FAVORITES"
    }
}
