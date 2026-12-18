package com.example.guardme

import android.app.*
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build

// Keeps the existing Flutter engine's bounded location requests eligible while locked.
// No boot receiver, background restart, SMS access or position storage here.
class LocationRefreshService : Service() {
    companion object {
        private const val CHANNEL = "location_refresh"
        var running = false
            private set

        fun allowed(context: Context): Boolean {
            if (context.checkSelfPermission(android.Manifest.permission.ACCESS_COARSE_LOCATION) !=
                PackageManager.PERMISSION_GRANTED) return false
            val manager = context.getSystemService(NotificationManager::class.java) ?: return false
            if (Build.VERSION.SDK_INT >= 24 && !manager.areNotificationsEnabled()) return false
            if (Build.VERSION.SDK_INT >= 26 &&
                manager.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) return false
            return true
        }
    }

    override fun onBind(intent: Intent?) = null

    @Suppress("DEPRECATION")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            check(allowed(this))
            val builder = if (Build.VERSION.SDK_INT >= 26) {
                getSystemService(NotificationManager::class.java)!!.createNotificationChannel(
                    NotificationChannel(CHANNEL, "Location refresh", NotificationManager.IMPORTANCE_LOW))
                Notification.Builder(this, CHANNEL)
            } else Notification.Builder(this)
            val open = PendingIntent.getActivity(this, 0,
                Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            startForeground(7214, builder.setSmallIcon(android.R.drawable.ic_menu_mylocation)
                .setContentTitle("GuardME location refresh")
                .setContentText("Saving the latest location for SOS. Turn off in GuardME Settings.")
                .setContentIntent(open).setOngoing(true).setOnlyAlertOnce(true).build())
            running = true
        } catch (_: Exception) {
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = false
        super.onDestroy()
    }
}
