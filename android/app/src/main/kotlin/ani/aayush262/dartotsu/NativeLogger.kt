package ani.aayush262.dartotsu

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.InputStreamReader
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.Calendar

class NativeLogger : FlutterPlugin {

    private lateinit var channel: MethodChannel
    private var logThread: Thread? = null
    @Volatile private var logProcess: Process? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val appStartTime = System.currentTimeMillis()

    // batching state
    private val logBuffer = mutableListOf<String>()
    @Volatile private var flushScheduled = false

    private companion object {
        private const val TAG = "NativeLogger"
        private const val FLUSH_INTERVAL_MS = 250L
        private val NOISE = listOf(
            "avc:  denied",
            "Access denied finding property",
            "FlagStore",
            "Suspending all threads",
            "Already have a pending vsync"
        )
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext

        channel = MethodChannel(binding.binaryMessenger, "native_logger")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startLogs" -> {
                    startLogStreaming(context)
                    result.success(null)
                }
                "playerMemory" -> {
                    val state = call.arguments as? String ?: "idle"
                    val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        // Never store a title, stream URL, account or extension name.
                        val label = when (state) {
                            "video" -> "video"
                            "reduced" -> "reduced"
                            else -> "idle"
                        }
                        try {
                            manager.setProcessStateSummary(label.toByteArray(Charsets.US_ASCII))
                        } catch (_: RuntimeException) {
                            // Android can throttle diagnostic updates.
                        }
                    }
                    // One check on entry, not periodic polling during playback.
                    val low = if (state == "video") {
                        try {
                            val snapshot = ActivityManager.MemoryInfo()
                            manager.getMemoryInfo(snapshot)
                            snapshot.lowMemory
                        } catch (_: RuntimeException) { false }
                    } else false
                    result.success(low)
                }
                "getCrashHistory" -> {
                    Thread({ result.success(exitRecords(context, true)) }, "asteru-report").start()
                }
                "clearCrashHistory" -> {
                    // Android owns the original records. Stop offering older ones locally.
                    context.getSharedPreferences("native_logger", Context.MODE_PRIVATE)
                        .edit().putLong("clearedThrough", System.currentTimeMillis()).apply()
                    result.success(null)
                }
                "getLastExit" -> {
                    // Binder and native crash reports can involve disk I/O.
                    Thread({
                        result.success(exitRecords(context, false).firstOrNull())
                    }, "asteru-exit").start()
                }
                "getCrashLogFileDir" -> {
                    result.success("${context.filesDir.absolutePath}/logs/JavaCrash.txt")
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun startLogStreaming(context: Context) {
        if (logThread != null) return

        val uid = context.applicationInfo.uid

        logThread = Thread {
            try {
                val process = Runtime.getRuntime().exec(
                    arrayOf(
                        "logcat",
                        "--uid=$uid",
                        "-v", "time",
                        "*:W",
                        "flutter:S",
                        "DartVM:S",
                        "FlutterJNI:S",
                        "FlutterActivity:S",
                        "io.flutter:S"
                    )
                )

                logProcess = process
                val reader = BufferedReader(InputStreamReader(process.inputStream))
                var line: String? = null

                while (!Thread.currentThread().isInterrupted &&
                    reader.readLine().also { line = it } != null
                ) {
                    val logLine = line ?: continue

                    val logTime = parseLogTime(logLine) ?: continue
                    if (logTime < appStartTime) continue
                    if (NOISE.any { logLine.contains(it) }) continue

                    synchronized(logBuffer) {
                        if (logBuffer.size < 128) logBuffer.add(logLine.take(2048))
                        scheduleFlush()
                    }
                }
            } catch (e: Exception) {
                Log.e(TAG, "Error reading logcat", e)
            }
        }.apply { start() }
    }

    private fun scheduleFlush() {
        if (flushScheduled) return
        flushScheduled = true

        mainHandler.postDelayed({
            val batch: List<String>
            synchronized(logBuffer) {
                batch = logBuffer.toList()
                logBuffer.clear()
                flushScheduled = false
            }

            if (batch.isNotEmpty()) {
                channel.invokeMethod("onLogs", batch)
            }
        }, FLUSH_INTERVAL_MS)
    }

    private fun exitRecords(context: Context, report: Boolean): List<String> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return emptyList()
        return try {
            val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            val prefs = context.getSharedPreferences("native_logger", Context.MODE_PRIVATE)
            val cleared = prefs.getLong("clearedThrough", 0L)
            val main = context.applicationInfo.processName
            val exits = manager.getHistoricalProcessExitReasons(context.packageName, 0, 24)
                .filter { it.timestamp > cleared && reasonOf(it.reason) != null }
                .sortedByDescending { it.timestamp }
            if (report) {
                // Read old reports on demand, even if the app has since been updated.
                val installed = context.packageManager.getPackageInfo(context.packageName, 0).lastUpdateTime
                return exits.take(5).map { info ->
                    val origin = if (info.timestamp < installed) "earlier" else "current"
                    formatExit(info, main, true) + "\nbuild=$origin"
                }
            }
            val info = exits.firstOrNull { it.processName == main }
                ?: exits.firstOrNull() ?: return emptyList()
            if (info.timestamp <= prefs.getLong("lastExitV2", 0L)) return emptyList()
            val summary = formatExit(info, main, false)
            prefs.edit().putLong("lastExitV2", info.timestamp).apply()
            listOf(summary)
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun reasonOf(reason: Int) = when (reason) {
        ApplicationExitInfo.REASON_CRASH -> "CRASH"
        ApplicationExitInfo.REASON_CRASH_NATIVE -> "CRASH_NATIVE"
        ApplicationExitInfo.REASON_ANR -> "ANR"
        ApplicationExitInfo.REASON_LOW_MEMORY -> "LOW_MEMORY"
        ApplicationExitInfo.REASON_SIGNALED -> "SIGNALED"
        ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "EXCESSIVE_RESOURCE_USAGE"
        ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "INITIALIZATION_FAILURE"
        ApplicationExitInfo.REASON_DEPENDENCY_DIED -> "DEPENDENCY_DIED"
        else -> null
    }

    @android.annotation.TargetApi(Build.VERSION_CODES.R)
    private fun formatExit(info: ApplicationExitInfo, main: String, report: Boolean): String {
        val trace = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            info.reason == ApplicationExitInfo.REASON_CRASH_NATIVE) {
            try {
                info.traceInputStream?.use {
                    if (report) NativeTrace.details(it) else NativeTrace.describe(it)
                }.orEmpty()
            } catch (_: Exception) { "" }
        } else ""
        val time = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(info.timestamp)
        val process = if (info.processName == main) "main" else "helper"
        val phase = when (info.processStateSummary?.toString(Charsets.US_ASCII)) {
            "video" -> "video"
            "reduced" -> "reduced"
            "idle" -> "idle"
            else -> "unknown"
        }
        return "reason=${reasonOf(info.reason)} status=${info.status} time=$time " +
            "rssKb=${info.rss} pssKb=${info.pss} importance=${info.importance} " +
            "process=$process phase=$phase\ntrace=$trace"
    }

    private fun parseLogTime(line: String): Long? {
        return try {
            val timePart = line.take(18) // MM-dd HH:mm:ss.SSS
            val now = Calendar.getInstance()

            val formatter = SimpleDateFormat(
                "yyyy-MM-dd HH:mm:ss.SSS",
                Locale.US
            )

            formatter.parse("${now.get(Calendar.YEAR)}-$timePart")?.time
        } catch (_: Exception) {
            null
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        logProcess?.destroy()
        logProcess = null
        logThread?.interrupt()
        logThread = null
    }
}