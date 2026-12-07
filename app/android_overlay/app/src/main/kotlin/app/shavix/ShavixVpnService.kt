package app.shavix

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import app.shavix.core.mobile.Mobile
import org.json.JSONObject
import java.util.concurrent.Executors

/**
 * Foreground service hosting the Shavix engine.
 * VPN mode: TUN -> tun2socks (Go) -> engine SOCKS5. The app excludes itself
 * from the VPN so the engine's resolver sockets never loop into the tunnel.
 */
class ShavixVpnService : VpnService() {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var netCallback: ConnectivityManager.NetworkCallback? = null
    private var firstNetwork = true
    private var currentArgs: StartArgs? = null

    private val ticker = object : Runnable {
        override fun run() {
            if (!running) return
            updateNotification()
            main.postDelayed(this, 2000)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            worker.execute { shutdown() }
            return START_NOT_STICKY
        }
        CoreRuntime.ensureInit(applicationContext)
        val args = StartArgs.fromJson(intent?.getStringExtra(EXTRA_ARGS)) ?: CoreRuntime.lastArgs(this)
        startForegroundCompat(buildNotification(getString(R.string.shavix_connecting_text)))
        if (args == null) {
            worker.execute { shutdown() }
            return START_NOT_STICKY
        }
        currentArgs = args
        worker.execute { launch(args) }
        return START_STICKY
    }

    private fun launch(args: StartArgs) {
        try {
            Mobile.stop()
            if (args.mode == "vpn") {
                val builder = Builder()
                    .setSession("Shavix")
                    .setMtu(MTU)
                    .addAddress("172.19.0.1", 30)
                    .addRoute("0.0.0.0", 0)
                    .addDnsServer("172.19.0.2")
                try {
                    builder.addAddress("fdfe:dcba:9876::1", 126)
                    builder.addRoute("::", 0)
                } catch (e: Exception) {
                    Log.w(TAG, "IPv6 unavailable: ${e.message}")
                }
                applySplit(builder, args)
                if (Build.VERSION.SDK_INT >= 29) builder.setMetered(false)
                val pfd = builder.establish() ?: throw IllegalStateException("VPN permission was revoked")
                val fd = pfd.detachFd() // Go owns and closes the fd from now on
                Mobile.startVPN(args.profile, fd.toLong(), MTU.toLong())
            } else {
                Mobile.startProxy(args.profile)
            }
            running = true
            main.post {
                registerNetworkWatch()
                main.removeCallbacks(ticker)
                main.post(ticker)
            }
        } catch (e: Exception) {
            Log.e(TAG, "start failed", e)
            running = false
            main.post { updateNotification(getString(R.string.shavix_error_text) + ": " + (e.message ?: "")) }
            shutdown()
        }
    }

    private fun applySplit(builder: Builder, args: StartArgs) {
        when (args.splitMode) {
            "include" -> {
                var added = 0
                for (pkg in args.apps) {
                    if (pkg == packageName) continue
                    try {
                        builder.addAllowedApplication(pkg); added++
                    } catch (_: Exception) {
                    }
                }
                if (added == 0) builder.addDisallowedApplication(packageName)
            }
            else -> {
                builder.addDisallowedApplication(packageName)
                if (args.splitMode == "exclude") {
                    for (pkg in args.apps) {
                        if (pkg == packageName) continue
                        try {
                            builder.addDisallowedApplication(pkg)
                        } catch (_: Exception) {
                        }
                    }
                }
            }
        }
    }

    private fun registerNetworkWatch() {
        if (netCallback != null) return
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        firstNetwork = true
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                if (currentArgs?.mode == "vpn") {
                    try {
                        setUnderlyingNetworks(arrayOf(network))
                    } catch (_: Exception) {
                    }
                }
                if (firstNetwork) {
                    firstNetwork = false
                } else {
                    worker.execute { Mobile.networkChanged() }
                }
            }
        }
        try {
            cm.registerDefaultNetworkCallback(cb)
            netCallback = cb
        } catch (e: Exception) {
            Log.w(TAG, "network callback failed: ${e.message}")
        }
    }

    private fun unregisterNetworkWatch() {
        val cb = netCallback ?: return
        netCallback = null
        try {
            (getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager).unregisterNetworkCallback(cb)
        } catch (_: Exception) {
        }
    }

    private fun shutdown() {
        try {
            Mobile.stop()
        } catch (e: Exception) {
            Log.w(TAG, "stop failed: ${e.message}")
        }
        running = false
        main.post {
            main.removeCallbacks(ticker)
            unregisterNetworkWatch()
            if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE) else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
            stopSelf()
        }
    }

    override fun onRevoke() {
        worker.execute { shutdown() }
    }

    override fun onDestroy() {
        main.removeCallbacks(ticker)
        unregisterNetworkWatch()
        if (running) {
            running = false
            try {
                Mobile.stop()
            } catch (_: Exception) {
            }
        }
        super.onDestroy()
    }

    // ---------------------------------------------------------------- notification

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= 26) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL) == null) {
                val ch = NotificationChannel(CHANNEL, "Shavix", NotificationManager.IMPORTANCE_LOW)
                ch.setShowBadge(false)
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun buildNotification(text: String): Notification {
        ensureChannel()
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), flags)
        val stop = PendingIntent.getService(
            this, 1, Intent(this, ShavixVpnService::class.java).setAction(ACTION_STOP), flags
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(R.drawable.ic_shavix_tile)
            .setContentTitle("Shavix")
            .setContentText(text)
            .setOngoing(true)
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(null, getString(R.string.shavix_stop), stop).build())
            .build()
    }

    private fun updateNotification(override: String? = null) {
        val text = override ?: try {
            val st = JSONObject(Mobile.status())
            when (st.optString("state")) {
                "connected" -> "↓ ${rate(st.optDouble("downRate", 0.0))}  ↑ ${rate(st.optDouble("upRate", 0.0))}  •  ${st.optInt("health")}%"
                "reconnecting" -> getString(R.string.shavix_reconnecting_text)
                "error" -> getString(R.string.shavix_error_text) + ": " + st.optString("error")
                else -> getString(R.string.shavix_connecting_text)
            }
        } catch (e: Exception) {
            getString(R.string.shavix_connecting_text)
        }
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        try {
            nm.notify(NOTIFICATION_ID, buildNotification(text))
        } catch (_: SecurityException) {
        }
    }

    private fun rate(bps: Double): String = when {
        bps >= 1024 * 1024 -> String.format("%.1f MB/s", bps / (1024 * 1024))
        bps >= 1024 -> String.format("%.0f KB/s", bps / 1024)
        else -> String.format("%.0f B/s", bps)
    }

    private fun startForegroundCompat(n: Notification) {
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, n)
        }
    }

    companion object {
        private const val TAG = "ShavixVpn"
        private const val CHANNEL = "shavix_tunnel"
        private const val NOTIFICATION_ID = 7
        private const val MTU = 1500
        const val ACTION_START = "app.shavix.START"
        const val ACTION_STOP = "app.shavix.STOP"
        const val EXTRA_ARGS = "args"

        @Volatile
        var running = false

        fun start(ctx: Context, args: StartArgs) {
            CoreRuntime.saveArgs(ctx, args)
            val i = Intent(ctx, ShavixVpnService::class.java)
                .setAction(ACTION_START)
                .putExtra(EXTRA_ARGS, args.toJson())
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
        }

        fun stop(ctx: Context) {
            if (!running) {
                try {
                    Mobile.stop()
                } catch (_: Exception) {
                }
            }
            ctx.startService(Intent(ctx, ShavixVpnService::class.java).setAction(ACTION_STOP))
        }
    }
}
