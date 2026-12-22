package com.syedarhamraza.dialer.widgets

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews
import com.syedarhamraza.dialer.MainActivity
import com.syedarhamraza.dialer.R

/** Home-screen quick-launch bar widget for One Dialer (Keypad, Calls, Contacts, Search). */
class QuickDialWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, buildViews(context))
        }
    }

    private fun buildViews(context: Context): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_quick_dial)
        bindTab(context, views, R.id.widget_btn_keypad, "keypad", 101)
        bindTab(context, views, R.id.widget_btn_calls, "calls", 102)
        bindTab(context, views, R.id.widget_btn_contacts, "contacts", 103)
        bindTab(context, views, R.id.widget_btn_search, "search", 104)
        return views
    }

    private fun bindTab(context: Context, views: RemoteViews, viewId: Int, tab: String, code: Int) {
        val intent = MainActivity.openTabIntent(context, tab)
        val pending = PendingIntent.getActivity(
            context,
            code,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        views.setOnClickPendingIntent(viewId, pending)
    }
}
