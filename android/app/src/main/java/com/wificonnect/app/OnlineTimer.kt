package com.wificonnect.app

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.edit
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import java.util.concurrent.TimeUnit

/** A quiet, ongoing "Connected to utarwifi · 1:12:05" notification while you're signed in. */
object OnlineTimer {
    private const val CHANNEL_ID = "online-timer"
    private const val NOTIFICATION_ID = 2

    private fun allowed(context: Context) =
        Build.VERSION.SDK_INT < 33 ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    /** When this stretch online began: the last sign-in within 12 hours, or now. */
    fun since(context: Context, now: Long = System.currentTimeMillis()): Long {
        val last = History.load(context).firstOrNull { it.result == HistoryEntry.Result.SIGNED_IN }
        return if (last != null && now - last.time < 12 * 60 * 60 * 1000L) last.time else now
    }

    fun show(context: Context, since: Long = since(context)) {
        if (!PortalSettings.load(context).onlineTimer || !allowed(context)) return
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, context.getString(R.string.timer_channel), NotificationManager.IMPORTANCE_LOW)
        )
        val network = PortalSettings.load(context).wifiName.ifEmpty { PortalSettings.DEFAULT_WIFI_NAME }
        val open = PendingIntent.getActivity(context, 2, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_status_wifi)
            .setContentTitle(context.getString(R.string.notify_connected_title, network))
            .setContentText(context.getString(R.string.stat_online_for))
            .setWhen(since)
            .setShowWhen(true)
            .setUsesChronometer(true)
            .setOngoing(true)
            .setSilent(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentIntent(open)
            .build()
        manager.notify(NOTIFICATION_ID, notification)
    }

    fun hide(context: Context) {
        context.getSystemService(NotificationManager::class.java).cancel(NOTIFICATION_ID)
    }

    /** Follows the main screen: there while connected, gone when signed out or off the Wi-Fi. */
    fun follow(context: Context, old: ConnectionState, new: ConnectionState) {
        when (new) {
            is ConnectionState.Connected -> if (old !is ConnectionState.Connected) show(context)
            ConnectionState.Idle, ConnectionState.SignedOut -> hide(context)
            else -> Unit
        }
    }
}

/** "Time to change your password?": a reminder every few months, if you turn it on. */
object PasswordReminder {
    private const val WORK = "password-reminder"
    private const val PREFS = "password-reminder"

    /** The password was just changed in the app: count from now. */
    fun passwordChanged(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit { putLong("changedAt", System.currentTimeMillis()) }
        schedule(context)
    }

    fun schedule(context: Context) {
        val work = WorkManager.getInstance(context)
        val days = PortalSettings.load(context).passwordReminderDays
        if (days <= 0) {
            work.cancelUniqueWork(WORK)
            return
        }
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!prefs.contains("changedAt")) prefs.edit { putLong("changedAt", System.currentTimeMillis()) }
        val due = prefs.getLong("changedAt", 0) + days * 24 * 3_600_000L
        // Overdue already: remind tomorrow instead of straight away.
        val delay = maxOf(due - System.currentTimeMillis(), 24 * 3_600_000L)
        work.enqueueUniqueWork(
            WORK,
            ExistingWorkPolicy.REPLACE,
            OneTimeWorkRequestBuilder<PasswordReminderWorker>().setInitialDelay(delay, TimeUnit.MILLISECONDS).build(),
        )
    }
}

class PasswordReminderWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val context = applicationContext
        val days = PortalSettings.load(context).passwordReminderDays
        if (days > 0) {
            AutoLogin.notifyAlways(
                context,
                context.getString(R.string.reminder_title),
                context.getString(R.string.reminder_body, days),
                id = 3,
            )
        }
        return Result.success()
    }
}
