package app.shavix

import android.content.Context
import app.shavix.core.mobile.Mobile
import org.json.JSONArray
import org.json.JSONObject

/** Arguments of the last start request (persisted for the QS tile and sticky restarts). */
data class StartArgs(
    val profile: String,
    val mode: String,
    val splitMode: String,
    val apps: ArrayList<String>,
) {
    fun toJson(): String = JSONObject()
        .put("profile", profile)
        .put("mode", mode)
        .put("splitMode", splitMode)
        .put("apps", JSONArray(apps))
        .toString()

    companion object {
        fun fromJson(raw: String?): StartArgs? {
            if (raw.isNullOrEmpty()) return null
            return try {
                val o = JSONObject(raw)
                val arr = o.optJSONArray("apps") ?: JSONArray()
                val apps = ArrayList<String>()
                for (i in 0 until arr.length()) apps.add(arr.getString(i))
                StartArgs(o.getString("profile"), o.optString("mode", "vpn"), o.optString("splitMode", "off"), apps)
            } catch (e: Exception) {
                null
            }
        }
    }
}

object CoreRuntime {
    @Volatile private var initialised = false

    fun ensureInit(ctx: Context) {
        if (initialised) return
        synchronized(this) {
            if (!initialised) {
                Mobile.init(ctx.filesDir.absolutePath)
                initialised = true
            }
        }
    }

    private const val PREFS = "shavix_native"

    fun saveArgs(ctx: Context, args: StartArgs) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString("last", args.toJson()).apply()
    }

    fun lastArgs(ctx: Context): StartArgs? =
        StartArgs.fromJson(ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("last", null))
}
