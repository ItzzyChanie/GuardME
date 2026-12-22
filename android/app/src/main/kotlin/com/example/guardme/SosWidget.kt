package com.example.guardme

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.widget.RemoteViews

class SosWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) {
            val intent = Intent(context, WidgetConfirmation::class.java)
                .setAction(WidgetRequest.ACTION)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            val click = PendingIntent.getActivity(context, id, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val views = RemoteViews(context.packageName, R.layout.sos_widget)
            views.setOnClickPendingIntent(R.id.sos_button, click)
            manager.updateAppWidget(id, views)
        }
    }

    companion object {
        fun installed(context: Context): IntArray = AppWidgetManager.getInstance(context)
            .getAppWidgetIds(ComponentName(context, SosWidget::class.java))

        fun pin(context: Context): Boolean {
            if (Build.VERSION.SDK_INT < 26) return false
            val manager = AppWidgetManager.getInstance(context)
            return runCatching {
                manager.isRequestPinAppWidgetSupported &&
                    manager.requestPinAppWidget(ComponentName(context, SosWidget::class.java), null, null)
            }.getOrDefault(false)
        }
    }
}

class WidgetConfirmation : TileConfirmation() {
    fun acceptsTap(restored: Boolean): Boolean = runCatching {
        WidgetRequest.accepts(intent.action,
            intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, 0), SosWidget.installed(this),
            restored || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0,
            locked || getSystemService(android.app.KeyguardManager::class.java)!!.isDeviceLocked,
            getSystemService(android.os.PowerManager::class.java)!!.isInteractive)
    }.getOrDefault(false)
}
