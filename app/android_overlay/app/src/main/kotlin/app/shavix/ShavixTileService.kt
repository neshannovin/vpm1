package app.shavix

import android.app.PendingIntent
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/** Quick Settings tile: one-swipe connect/disconnect with the last profile. */
class ShavixTileService : TileService() {
    private val main = Handler(Looper.getMainLooper())

    override fun onStartListening() {
        super.onStartListening()
        refresh()
    }

    override fun onClick() {
        super.onClick()
        if (ShavixVpnService.running) {
            ShavixVpnService.stop(this)
        } else {
            val args = CoreRuntime.lastArgs(this)
            if (args == null || (args.mode == "vpn" && VpnService.prepare(this) != null)) {
                openApp()
                return
            }
            CoreRuntime.ensureInit(applicationContext)
            ShavixVpnService.start(this, args)
        }
        main.postDelayed({ refresh() }, 700)
    }

    private fun openApp() {
        val intent = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= 34) {
            val pi = PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE)
            startActivityAndCollapse(pi)
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }

    private fun refresh() {
        val tile = qsTile ?: return
        tile.state = if (ShavixVpnService.running) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = "Shavix"
        tile.updateTile()
    }
}
