package app.shavix

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import app.shavix.core.mobile.Mobile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var pendingVpnResult: MethodChannel.Result? = null
    private var pendingLink: String? = null
    private val io = Executors.newCachedThreadPool()
    private val main = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        CoreRuntime.ensureInit(applicationContext)
        pendingLink = intent?.dataString
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.shavix/core")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "prepareVpn" -> {
                        requestNotificationPermission()
                        val prepare = VpnService.prepare(this)
                        if (prepare == null) {
                            result.success(true)
                        } else {
                            pendingVpnResult = result
                            @Suppress("DEPRECATION")
                            startActivityForResult(prepare, REQ_VPN)
                        }
                    }
                    "start" -> {
                        requestNotificationPermission()
                        val args = StartArgs(
                            profile = call.argument<String>("profile") ?: "",
                            mode = call.argument<String>("mode") ?: "vpn",
                            splitMode = call.argument<String>("splitMode") ?: "off",
                            apps = ArrayList(call.argument<List<String>>("apps") ?: emptyList()),
                        )
                        ShavixVpnService.start(this, args)
                        result.success(true)
                    }
                    "stop" -> {
                        ShavixVpnService.stop(this)
                        result.success(true)
                    }
                    "status" -> result.success(Mobile.status())
                    "logs" -> {
                        val after = (call.argument<Number>("after") ?: 0).toLong()
                        val max = (call.argument<Number>("max") ?: 500).toLong()
                        result.success(Mobile.logs(after, max))
                    }
                    "clearLogs" -> {
                        Mobile.clearLogs()
                        result.success(true)
                    }
                    "scanStart" -> background(result) {
                        Mobile.scanStart(call.argument<String>("profile") ?: "")
                        true
                    }
                    "scanStatus" -> result.success(Mobile.scanStatus())
                    "scanStop" -> {
                        Mobile.scanStop()
                        result.success(true)
                    }
                    "apps" -> background(result) { listApps() }
                    "takeLink" -> {
                        result.success(pendingLink)
                        pendingLink = null
                    }
                    "version" -> result.success(Mobile.version())
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("shavix", e.message ?: e.toString(), null)
            }
        }
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        io.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("shavix", e.message ?: e.toString(), null) }
            }
        }
    }

    private fun listApps(): List<Map<String, String>> {
        val pm = packageManager
        @Suppress("DEPRECATION")
        val installed = pm.getInstalledApplications(PackageManager.GET_META_DATA)
        return installed
            .filter { it.packageName != packageName && pm.getLaunchIntentForPackage(it.packageName) != null }
            .map { mapOf("pkg" to it.packageName, "label" to pm.getApplicationLabel(it).toString()) }
    }

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIF)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val link = intent.dataString ?: return
        val ch = channel
        if (ch != null) ch.invokeMethod("onLink", link) else pendingLink = link
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_VPN) {
            pendingVpnResult?.success(resultCode == RESULT_OK)
            pendingVpnResult = null
        }
    }

    companion object {
        private const val REQ_VPN = 4201
        private const val REQ_NOTIF = 4202
    }
}
