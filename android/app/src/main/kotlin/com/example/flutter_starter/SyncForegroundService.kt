package com.example.flutter_starter

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log

internal data class SyncNotification(val title: String, val detail: String, val percent: Int?)

/** Hosts the UI engine's current transfer, without launching a second database or scheduler. */
class SyncForegroundService : Service() {
    companion object {
        internal const val CHANNEL = "comic_sync_progress"
        private const val NOTIFICATION = 7102
        internal var running: SyncForegroundService? = null
            private set
    }

    private val manager by lazy { getSystemService(NotificationManager::class.java) }
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "同步进度", NotificationManager.IMPORTANCE_LOW),
            )
        }
        val bridge = SyncBackgroundBridge.retained
        // Even if the job completed before delivery, fulfill the platform's
        // startForegroundService contract before removing the notification.
        val progress = bridge?.progress
        val initial = notification(progress ?: SyncNotification("漫画同步", "", null))
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(NOTIFICATION, initial, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(NOTIFICATION, initial)
            }
            running = this
            if (progress == null) {
                finish()
            } else if (wakeLock == null) {
                wakeLock = getSystemService(PowerManager::class.java)
                    .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "comicReader:sync").apply {
                        setReferenceCounted(false)
                        acquire(6 * 60 * 60 * 1000L)
                    }
            }
        } catch (error: RuntimeException) {
            Log.w("ComicSync", "Foreground sync promotion failed", error)
            finish()
            bridge?.expired()
        }
        return START_NOT_STICKY
    }

    @Suppress("DEPRECATION")
    private fun notification(progress: SyncNotification): Notification {
        val intent = Intent(this, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val open = PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        if (Build.VERSION.SDK_INT >= 31) builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        return builder
            .setSmallIcon(R.drawable.ic_sync_notification)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentTitle(progress.title)
            .setContentText(progress.detail)
            .setProgress(100, progress.percent ?: 0, progress.percent == null)
            .setContentIntent(open)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setShowWhen(false)
            .build()
    }

    internal fun showProgress(progress: SyncNotification) {
        manager.notify(NOTIFICATION, notification(progress))
    }

    internal fun finish() {
        if (running === this) running = null
        if (wakeLock?.isHeld == true) wakeLock?.release()
        wakeLock = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        val host = SyncBackgroundBridge.retained
        finish()
        host?.expired()
    }

    override fun onDestroy() {
        if (running === this) {
            val host = SyncBackgroundBridge.retained
            finish()
            host?.expired()
        }
        super.onDestroy()
    }
}
