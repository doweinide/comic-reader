package com.example.flutter_starter

import android.Manifest
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

/** Retains the existing Riverpod / Drift engine only while its sync is running. */
internal class SyncBackgroundBridge private constructor(
    private val context: Context,
    val engine: FlutterEngine,
) {
    companion object {
        const val NOTIFICATION_REQUEST = 7002
        var retained: SyncBackgroundBridge? = null
            private set

        fun attach(activity: MainActivity, engine: FlutterEngine): SyncBackgroundBridge {
            val bridge = retained?.takeIf { it.engine === engine }
                ?: SyncBackgroundBridge(activity.applicationContext, engine)
            bridge.activity = activity
            return bridge
        }
    }

    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "comic_reader/sync_background")
    private val main = Handler(Looper.getMainLooper())
    private var activity: MainActivity? = null
    private var pendingPermission: MethodChannel.Result? = null
    private var expiring = false
    var progress: SyncNotification? = null
        private set

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "devicePairingFingerprint" -> result.success(devicePairingFingerprint())
                "requestNotificationPermission" -> requestPermission(result)
                "update" -> {
                    val next = SyncNotification(
                        call.argument<String>("title").orEmpty().ifBlank { "漫画同步" },
                        call.argument<String>("detail").orEmpty(),
                        call.argument<Number>("progress")?.toInt()?.coerceIn(0, 100),
                    )
                    result.success(update(next))
                }
                "stop" -> {
                    result.success(null)
                    if (!expiring) finish()
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun devicePairingFingerprint(): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val androidId = Settings.Secure.getString(context.contentResolver, Settings.Secure.ANDROID_ID)
            ?.takeIf { it.isNotBlank() } ?: return null
        val digest = MessageDigest.getInstance("SHA-256")
            .digest("${context.packageName}:comic-reader-pairing-v1:$androidId".toByteArray(Charsets.UTF_8))
        return digest.take(16).joinToString("") { "%02x".format(it.toInt() and 0xff) }
    }

    private fun update(next: SyncNotification): Boolean {
        if (expiring || (retained != null && retained !== this)) return false
        if (progress == next) return true
        if (progress == null) {
            val intent = Intent(context, SyncForegroundService::class.java)
            try {
                if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent)
                else context.startService(intent)
            } catch (error: RuntimeException) {
                // Android 12+ can reject a passive peer's first start while the
                // app is already in the background. Dart retries when visible.
                Log.w("ComicSync", "Foreground sync unavailable", error)
                return false
            }
            retained = this
        }
        progress = next
        try {
            SyncForegroundService.running?.showProgress(next)
        } catch (error: RuntimeException) {
            // The initial foreground notification is still active. Keep the
            // service lease so the terminal update can release it normally.
            Log.w("ComicSync", "Could not refresh progress notification", error)
        }
        return true
    }

    fun detach(host: MainActivity) {
        if (activity !== host) return
        activity = null
        notificationPermissionResult()
        if (retained !== this) channel.setMethodCallHandler(null)
    }

    private fun notificationsEnabled() =
        context.getSystemService(NotificationManager::class.java).areNotificationsEnabled() &&
            (Build.VERSION.SDK_INT < 26 ||
                context.getSystemService(NotificationManager::class.java)
                    .getNotificationChannel(SyncForegroundService.CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)

    private fun requestPermission(result: MethodChannel.Result) {
        val host = activity
        if (Build.VERSION.SDK_INT < 33 ||
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED ||
            host == null || host.isFinishing || host.isDestroyed || pendingPermission != null) {
            result.success(notificationsEnabled())
            return
        }
        pendingPermission = result
        try {
            host.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATION_REQUEST)
        } catch (error: RuntimeException) {
            notificationPermissionResult()
        }
    }

    fun notificationPermissionResult() {
        pendingPermission?.success(notificationsEnabled())
        pendingPermission = null
    }

    fun expired() {
        if (expiring || retained !== this) return
        expiring = true
        // The service stops immediately. Keep the isolate just long enough for
        // cancellation to persist offsets, even when its Activity is gone.
        val release = Runnable {
            if (expiring) {
                expiring = false
                finish()
            }
        }
        main.postDelayed(release, 10_000)
        channel.invokeMethod("expired", null, object : MethodChannel.Result {
            private fun complete() {
                main.removeCallbacks(release)
                release.run()
            }
            override fun success(result: Any?) = complete()
            override fun error(code: String, message: String?, details: Any?) = complete()
            override fun notImplemented() = complete()
        })
    }

    private fun finish() {
        if (retained !== this) return
        progress = null
        SyncForegroundService.running?.finish()
        // Dart may call stop and update back-to-back. Release a detached engine
        // on the next turn so the stop reply is delivered first.
        if (activity != null) {
            retained = null
        } else {
            main.post {
                if (retained === this && progress == null) {
                    retained = null
                    if (activity == null) {
                        channel.setMethodCallHandler(null)
                        engine.destroy()
                    }
                }
            }
        }
    }
}
