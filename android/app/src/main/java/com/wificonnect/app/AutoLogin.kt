package com.wificonnect.app

import androidx.work.workDataOf
import androidx.work.WorkerParameters
import androidx.work.WorkManager
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.ExistingWorkPolicy
import androidx.work.CoroutineWorker
import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

/**
 * Signs in automatically: Android wakes [CaptivePortalReceiver] whenever a Wi-Fi network
 * with a login page appears, even when the app isn't open.
 */
object AutoLogin {
    private const val CHANNEL_ID = "sign-in"
    private const val NOTIFICATION_ID = 1

    fun sync(context: Context) {
        val settings = PortalSettings.load(context)
        val cm = context.getSystemService(ConnectivityManager::class.java)
        val intent = callbackIntent(context)
        runCatching { cm.unregisterNetworkCallback(intent) }
        if (settings.autoLogin) {
            val request = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .addCapability(NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL)
                .build()
            cm.registerNetworkCallback(request, intent)
        }
        KeepAliveWorker.sync(context, settings.staySignedIn || settings.alertLoggedOut)
    }

    private fun callbackIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, CaptivePortalReceiver::class.java),
            // Mutable so Android can attach the network that appeared.
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
        )

    suspend fun run(context: Context, network: Network?, trigger: SignInTrigger = SignInTrigger.AUTOMATIC) {
        if (!Credentials.isConfigured(context)) return
        val wifi = network ?: PortalLogin.wifiNetwork(context)
        // You chose Disconnect on this connection: don't sign straight back in on your behalf.
        if (trigger != SignInTrigger.WIDGET && SignInStatus.signedOutOn(context, wifi)) return
        val before = SignInStatus.load(context)
        try {
            val outcome = PortalLogin.logIn(context, wifi, trigger)
            if (outcome == LoginOutcome.LOGGED_IN) {
                notifySignedIn(context)
                OnlineTimer.show(context)
            }
        } catch (e: LoginError.OtherNetwork) {
            // Not the school Wi-Fi: nothing to do, and nothing to tell you.
        } catch (e: LoginError.NotSchoolPortal) {
            // Only when you join the Wi-Fi, not every 15 minutes from Stay Signed In.
            if (trigger == SignInTrigger.AUTOMATIC) {
                notify(context, context.getString(R.string.notify_failed_title), e.describe(context))
            }
            // Not the school Wi-Fi: nothing to do, and nothing to tell you.
        } catch (e: LoginError) {
            // Stay Signed In tries every 15 minutes: only tell you when something new goes wrong.
            val repeat = trigger == SignInTrigger.BACKGROUND && before?.kind == SignInStatus.Kind.FAILED &&
                before.message == e.describe(context)
            if (!repeat) notify(context, context.getString(R.string.notify_failed_title), e.describe(context))
        }
    }

    /** "Connected to utarwifi": shown when the app signs you in on its own. */
    fun notifySignedIn(context: Context) {
        val network = PortalSettings.load(context).wifiName.ifEmpty { PortalSettings.DEFAULT_WIFI_NAME }
        notify(
            context,
            context.getString(R.string.notify_connected_title, network),
            context.getString(R.string.notify_connected_body),
        )
    }

    /**
     * "Logged out of utarwifi": the campus Wi-Fi signed you out and the app didn't sign you back in.
     * At most once an hour. Tapping it opens the app and signs in.
     */
    fun notifyLoggedOut(context: Context) {
        val prefs = context.getSharedPreferences("alerts", Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        if (now - prefs.getLong("loggedOutAt", 0) < 60 * 60 * 1000L) return
        prefs.edit().putLong("loggedOutAt", now).apply()
        val network = PortalSettings.load(context).wifiName.ifEmpty { PortalSettings.DEFAULT_WIFI_NAME }
        val connect = Intent(context, MainActivity::class.java)
            .putExtra(MainActivity.CONNECT_NOW, true)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        notifyAlways(
            context,
            context.getString(R.string.logged_out_title, network),
            context.getString(R.string.logged_out_body),
            open = PendingIntent.getActivity(context, 4, connect, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT),
        )
    }

    /** Posts a notification whatever the Notify When Connected setting says (it has its own setting). */
    fun notifyAlways(context: Context, title: String, message: String, id: Int = NOTIFICATION_ID, open: PendingIntent? = null) {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) return
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, context.getString(R.string.notify_channel), NotificationManager.IMPORTANCE_DEFAULT)
        )
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_status_wifi)
            .setContentTitle(title)
            .setContentText(message)
            .setStyle(NotificationCompat.BigTextStyle().bigText(message))
            .setContentIntent(open ?: PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE))
            .setAutoCancel(true)
            .build()
        manager.notify(id, notification)
    }

    private fun notify(context: Context, title: String, message: String) {
        if (!PortalSettings.load(context).notifyOnConnect) return
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) return

        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, context.getString(R.string.notify_channel), NotificationManager.IMPORTANCE_DEFAULT)
        )
        val open = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_status_wifi)
            .setContentTitle(title)
            .setContentText(message)
            .setStyle(NotificationCompat.BigTextStyle().bigText(message))
            .setContentIntent(open)
            .setAutoCancel(true)
            .setTimeoutAfter(10 * 60_000)
            .build()
        manager.notify(NOTIFICATION_ID, notification)
    }
}

class CaptivePortalReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val network = if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(ConnectivityManager.EXTRA_NETWORK, Network::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(ConnectivityManager.EXTRA_NETWORK)
        }
        // Sign in as background work: a receiver gets only a few seconds, and a slow login page
        // can take longer than that.
        AutoLoginWorker.enqueue(context, network, SignInTrigger.AUTOMATIC)
    }
}

/** Signs in on the Wi-Fi that just showed a login page. */
class AutoLoginWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val handle = inputData.getLong(NETWORK, -1L)
        val network = if (handle >= 0) runCatching { Network.fromNetworkHandle(handle) }.getOrNull() else null
        val trigger = runCatching { SignInTrigger.valueOf(inputData.getString(TRIGGER).orEmpty()) }
            .getOrDefault(SignInTrigger.AUTOMATIC)
        AutoLogin.run(applicationContext, network, trigger)
        if (trigger == SignInTrigger.WIDGET) StatusWidget.updateAll(applicationContext)
        return Result.success()
    }

    companion object {
        private const val NETWORK = "network"
        private const val TRIGGER = "trigger"

        /**
         * One sign-in per Wi-Fi connection: a repeat event for the same connection doesn't cancel
         * the one in progress, and a new building's Wi-Fi gets its own.
         */
        fun enqueue(context: Context, network: Network?, trigger: SignInTrigger) {
            val request = OneTimeWorkRequestBuilder<AutoLoginWorker>()
                .setInputData(workDataOf(NETWORK to (network?.networkHandle ?: -1L), TRIGGER to trigger.name))
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork(
                "sign-in-${trigger.name}-${network?.networkHandle ?: "wifi"}", ExistingWorkPolicy.KEEP, request,
            )
        }
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        AutoLogin.sync(context)
    }
}
