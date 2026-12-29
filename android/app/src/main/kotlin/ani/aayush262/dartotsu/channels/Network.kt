package ani.aayush262.dartotsu.channels

import android.app.Activity
import android.content.Context
import android.net.ConnectivityManager
import android.net.wifi.WifiManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

private var multicastLock: WifiManager.MulticastLock? = null

fun Activity.registerNetwork(messenger: BinaryMessenger) {
    // Filesystem queries must not block video controls on the UI thread.
    val app = applicationContext
    MethodChannel(
        messenger, "asteru/episode-cache",
        io.flutter.plugin.common.StandardMethodCodec.INSTANCE,
        messenger.makeBackgroundTaskQueue()
    ).setMethodCallHandler { call, result ->
        if (call.method != "budget") {
            result.notImplemented()
        } else {
            try {
                val manager = app.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                val dir = app.cacheDir
                result.success(mapOf(
                    "directory" to dir.absolutePath,
                    "free" to dir.usableSpace,
                    "metered" to manager.isActiveNetworkMetered
                ))
            } catch (_: Exception) {
                result.success(null)
            }
        }
    }

    MethodChannel(messenger, "dartotsu/network")
        .setMethodCallHandler { call, result ->
            when (call.method) {
                "isMetered" -> {
                    val manager = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                    result.success(manager.isActiveNetworkMetered)
                }
                "acquireMulticastLock" -> {
                    try {
                        val manager = getSystemService(Context.WIFI_SERVICE) as? WifiManager
                        val lock = multicastLock ?: manager
                            ?.createMulticastLock("dartotsu-cast-discovery")
                            ?.apply { setReferenceCounted(false) }
                        if (lock == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        if (!lock.isHeld) lock.acquire()
                        multicastLock = lock
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "releaseMulticastLock" -> {
                    try {
                        multicastLock?.takeIf { it.isHeld }?.release()
                    } catch (_: Exception) {
                    } finally {
                        multicastLock = null
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
}
