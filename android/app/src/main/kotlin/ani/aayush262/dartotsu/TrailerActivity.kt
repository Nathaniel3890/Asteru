package ani.aayush262.dartotsu

import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.pm.ActivityInfo
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.text.TextUtils
import android.view.View
import android.view.ViewGroup
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** A private screen in the same Android task. Only the embedded YouTube
 * player handles the media, including its own controls and captions. */
class TrailerActivity : ComponentActivity() {
    companion object {
        private val validId = Regex("[a-zA-Z0-9_-]{11}")

        private fun watchUrl(id: String) = Uri.parse("https://www.youtube.com/watch?v=$id")

        fun register(activity: Activity, messenger: BinaryMessenger) {
            MethodChannel(messenger, "asteru/youtube").setMethodCallHandler { call, result ->
                if (call.method != "play" && call.method != "openExternal") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val id = call.argument<String>("id")
                if (id == null || !validId.matches(id)) {
                    result.error("id", "Invalid YouTube video ID", null)
                    return@setMethodCallHandler
                }
                try {
                    if (call.method == "openExternal") {
                        // Respect the user's Android link handler. No fixed package or chooser.
                        activity.startActivity(Intent(Intent.ACTION_VIEW, watchUrl(id)))
                    } else {
                        activity.startActivity(Intent(activity, TrailerActivity::class.java)
                            .putExtra("id", id)
                            .putExtra("title", call.argument<String>("title")?.take(300)))
                    }
                    result.success(null)
                } catch (e: Exception) {
                    result.error("trailer", e.message, null)
                }
            }
        }
    }

    private lateinit var root: FrameLayout
    private lateinit var videoId: String
    private var web: WebView? = null
    private var fullscreen: View? = null
    private var callback: WebChromeClient.CustomViewCallback? = null
    private var previousOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
    private val origin get() = "https://$packageName"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        videoId = intent.getStringExtra("id").orEmpty()
        if (!validId.matches(videoId)) {
            finish()
            return
        }
        WindowCompat.setDecorFitsSystemWindows(window, false)
        root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        setContentView(root)
        ViewCompat.setOnApplyWindowInsetsListener(root) { view, insets ->
            val edges = insets.getInsets(WindowInsetsCompat.Type.systemBars() or
                WindowInsetsCompat.Type.displayCutout())
            if (fullscreen == null) {
                view.setPadding(edges.left, edges.top, edges.right, edges.bottom)
            } else {
                view.setPadding(0, 0, 0, 0)
            }
            insets
        }
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                if (fullscreen != null) exitFullscreen() else finish()
            }
        })
        loadPlayer()
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun loadPlayer() {
        try {
            val template = assets.open("asteru_trailer.html").bufferedReader().use { it.readText() }
            val title = intent.getStringExtra("title") ?: "Trailer"
            val html = template.replace("__VIDEO_ID__", videoId)
                .replace("__ORIGIN__", origin)
                .replace("__TITLE__", TextUtils.htmlEncode(title))
            val player = WebView(this)
            web = player
            player.setBackgroundColor(Color.BLACK)
            player.settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                allowFileAccess = false
                allowContentAccess = false
                // Asteru creates this screen only after the viewer taps Play.
                mediaPlaybackRequiresUserGesture = false
            }
            player.webChromeClient = object : WebChromeClient() {
                override fun onShowCustomView(view: View, listener: WebChromeClient.CustomViewCallback) {
                    if (fullscreen != null || isFinishing) {
                        listener.onCustomViewHidden()
                        return
                    }
                    fullscreen = view
                    callback = listener
                    previousOrientation = requestedOrientation
                    root.addView(view, FrameLayout.LayoutParams(-1, -1))
                    root.setPadding(0, 0, 0, 0)
                    WindowCompat.getInsetsController(window, root).apply {
                        systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                        hide(WindowInsetsCompat.Type.systemBars())
                    }
                    requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                }

                override fun onHideCustomView() = exitFullscreen()
            }
            player.webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                    if (!request.isForMainFrame) return false
                    val url = request.url
                    // Keep the local wrapper in place. Never turn a failed
                    // embed, redirect or autoplay error into an external launch.
                    if (!request.hasGesture()) return true
                    when {
                        url.toString() == "$origin/close" -> finish()
                        url.toString() == "$origin/retry" ->
                            view.loadDataWithBaseURL("$origin/", html, "text/html", "UTF-8", null)
                        url.scheme == "https" && (url.host == "youtube.com" ||
                            url.host?.endsWith(".youtube.com") == true || url.host == "youtu.be") ->
                            openExternal(url)
                    }
                    return true
                }

                override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                    if (view === web) {
                        releasePlayer()
                        if (!isFinishing && !isDestroyed) showFailure()
                    }
                    return true
                }
            }
            root.addView(player, FrameLayout.LayoutParams(-1, -1))
            // A real HTTPS base supplies the app identity as the iframe Referer.
            player.loadDataWithBaseURL("$origin/", html, "text/html", "UTF-8", null)
        } catch (_: Exception) {
            releasePlayer()
            showFailure()
        }
    }

    private fun openExternal(url: Uri) {
        try {
            startActivity(Intent(Intent.ACTION_VIEW, url))
        } catch (_: Exception) {
            Toast.makeText(this, "Could not open YouTube", Toast.LENGTH_SHORT).show()
        }
    }

    private fun showFailure() {
        AlertDialog.Builder(this)
            .setTitle("Trailer unavailable")
            .setMessage("The in-app player stopped or Android WebView is unavailable.")
            .setPositiveButton("Retry") { _, _ -> loadPlayer() }
            .setNeutralButton("YouTube") { _, _ ->
                openExternal(watchUrl(videoId))
                finish()
            }
            .setNegativeButton("Close") { _, _ -> finish() }
            .setOnCancelListener { finish() }
            .show()
    }

    private fun exitFullscreen() {
        val view = fullscreen ?: return
        val listener = callback
        fullscreen = null
        callback = null
        root.removeView(view)
        listener?.onCustomViewHidden()
        if (!isFinishing && !isDestroyed) {
            WindowCompat.getInsetsController(window, root).show(WindowInsetsCompat.Type.systemBars())
            requestedOrientation = previousOrientation
            ViewCompat.requestApplyInsets(root)
        }
    }

    override fun onPause() {
        web?.evaluateJavascript("window.pauseTrailer && window.pauseTrailer()", null)
        web?.onPause()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        web?.onResume()
    }

    private fun releasePlayer() {
        exitFullscreen()
        val player = web ?: return
        web = null
        (player.parent as? ViewGroup)?.removeView(player)
        player.destroy()
    }

    override fun onDestroy() {
        releasePlayer()
        super.onDestroy()
    }
}
