package id.alumniconnect.alumni_connect

import android.app.Dialog
import android.app.Notification
import android.content.Context
import android.view.View
import android.view.ViewGroup
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.ByteArrayOutputStream
import kotlin.math.min
import kotlin.math.max
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.embedding.android.FlutterActivity
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.install.model.UpdateAvailability

class MainActivity : FlutterActivity() {
    private var linkChannel: MethodChannel? = null
    private var pendingLink: String? = null
    private val famLinkHosts = setOf("famedia.web.id", "fam-media-api.mukhulwigati.workers.dev")

    private fun famLink(intent: Intent?): String? {
        val uri = intent?.data ?: return null
        if (uri.scheme == "https" && uri.host == "famedia.web.id" &&
            uri.port in setOf(-1, 443) && uri.userInfo == null &&
            uri.path in setOf("/aktivasi/", "/aktivasi", "/buka-aplikasi/", "/buka-aplikasi")) {
            return uri.toString()
        }
        return if (uri.scheme == "https" && uri.host in famLinkHosts &&
            (uri.path?.startsWith("/post/") == true ||
                uri.path?.matches(Regex("/[a-z0-9_]{3,30}/status/[0-9]{1,19}/?")) == true)) uri.toString() else null
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        famLink(intent)?.let { link ->
            pendingLink = link
            linkChannel?.let { channel ->
                channel.invokeMethod("link", link, object : MethodChannel.Result {
                    override fun success(result: Any?) {
                        if (pendingLink == link) pendingLink = null
                    }
                    override fun error(code: String, message: String?, details: Any?) {}
                    override fun notImplemented() {}
                })
            }
        }
    }

    /** Play alone decides whether this installed account/app is eligible. */
    private fun playInstalled(): Boolean = try {
        val installer = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            packageManager.getInstallSourceInfo(packageName).installingPackageName
        } else {
            @Suppress("DEPRECATION")
            packageManager.getInstallerPackageName(packageName)
        }
        installer == "com.android.vending"
    } catch (_: Exception) { false }

    @Suppress("DEPRECATION")
    private fun installedVersion(): Long {
        val info = packageManager.getPackageInfo(packageName, 0)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode
        else info.versionCode.toLong()
    }

    private fun playUpdate(result: MethodChannel.Result, openStore: Boolean, expected: Int? = null) {
        var completed = false
        fun finish(value: Any?) {
            if (!completed) {
                completed = true
                result.success(value)
            }
        }
        fun unavailable() { finish(if (openStore) false else null) }
        if (!playInstalled() || isFinishing || isDestroyed ||
            (openStore && (expected == null || expected <= 0 || !hasWindowFocus()))) {
            unavailable()
            return
        }
        // Never launch Play belatedly after the Flutter call has timed out.
        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({ unavailable() }, 7000L)
        try {
            AppUpdateManagerFactory.create(applicationContext).appUpdateInfo
                .addOnSuccessListener { info ->
                    if (completed) return@addOnSuccessListener
                    try {
                        if (isFinishing || isDestroyed || !playInstalled() ||
                            (openStore && !hasWindowFocus()) ||
                            info.updateAvailability() != UpdateAvailability.UPDATE_AVAILABLE) {
                            unavailable()
                            return@addOnSuccessListener
                        }
                        val version = info.availableVersionCode()
                        if (version <= 0 || version.toLong() <= installedVersion()) {
                            unavailable()
                            return@addOnSuccessListener
                        }
                        if (!openStore) {
                            finish(version)
                        } else if (version != expected) {
                            // A new eligibility/version decision must be shown afresh.
                            unavailable()
                        } else {
                            val store = Intent(Intent.ACTION_VIEW,
                                android.net.Uri.parse("market://details?id=$packageName"))
                                .setPackage("com.android.vending")
                            startActivity(store)
                            finish(true)
                        }
                    } catch (_: Exception) { unavailable() }
                }
                .addOnFailureListener { unavailable() }
                .addOnCanceledListener { unavailable() }
        } catch (_: Exception) { unavailable() }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "fam-youtube-player", object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
                override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
                    FamYoutubeView(context, this@MainActivity, args as? String)
            }
        )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fam/play-update").setMethodCallHandler { call, result ->
            when (call.method) {
                "availableVersion" -> playUpdate(result, false)
                "openUpdate" -> playUpdate(result, true, call.arguments as? Int)
                else -> result.notImplemented()
            }
        }
        pendingLink = famLink(intent)
        linkChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fam/links")
        linkChannel?.setMethodCallHandler { call, result ->
            if (call.method == "initialLink") {
                result.success(pendingLink)
                pendingLink = null
            } else if (call.method == "shareLink") {
                val link = call.arguments as? String
                val uri = link?.let { android.net.Uri.parse(it) }
                if (uri?.scheme != "https" || uri.host !in famLinkHosts) {
                    result.success(false)
                } else {
                    try {
                        val share = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, link)
                        startActivity(Intent.createChooser(share, "Bagikan postingan FAMEDIA"))
                        result.success(true)
                    } catch (_: android.content.ActivityNotFoundException) {
                        result.success(false)
                    }
                }
            } else result.notImplemented()
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fam/photo-cache").setMethodCallHandler { call, result ->
            val folder = java.io.File(cacheDir, "fam-private-photos")
            val token = call.argument<String>("token") ?: ""
            val id = call.argument<String>("id") ?: ""
            try {
                if (call.method == "clear") {
                    folder.deleteRecursively()
                    result.success(null)
                    return@setMethodCallHandler
                }
                if (token.isEmpty() || !id.matches(Regex("[0-9a-fA-F-]{36}"))) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                val scope = java.security.MessageDigest.getInstance("SHA-256").digest(token.toByteArray()).joinToString("") { "%02x".format(it.toInt() and 255) }
                folder.mkdirs()
                val file = java.io.File(folder, "$scope-$id")
                val now = System.currentTimeMillis()
                val ttl = 10 * 60 * 1000L
                folder.listFiles()?.filter { now - it.lastModified() > ttl || !it.name.startsWith("$scope-") }?.forEach { it.delete() }
                when (call.method) {
                    "read" -> result.success(if (file.isFile && file.length() in 1L..2097152L && now - file.lastModified() in 0..ttl) file.readBytes() else null)
                    "remove" -> { file.delete(); result.success(null) }
                    "write" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes != null && bytes.size in 1..2097152) {
                            file.writeBytes(bytes)
                            val files = folder.listFiles()?.sortedBy { it.lastModified() } ?: emptyList()
                            var total = files.sumOf { it.length() }
                            for (item in files) {
                                if (total <= 16 * 1024 * 1024L) break
                                val size = item.length()
                                if (item.delete()) total -= size
                            }
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.success(null) }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fam/image").setMethodCallHandler { call, result ->
            if (call.method != "webp") { result.notImplemented(); return@setMethodCallHandler }
            val bytes = call.argument<ByteArray>("bytes")
            val width = call.argument<Int>("width") ?: 1440
            val height = call.argument<Int>("height") ?: 1440
            val target = call.argument<Int>("target") ?: 200000
            if (bytes == null || bytes.size > 8388608 || width !in 1..1920 || height !in 1..1920) {
                result.error("invalid_image", "Invalid image input", null)
                return@setMethodCallHandler
            }
            Thread {
                var bitmap: Bitmap? = null
                var scaled: Bitmap? = null
                try {
                    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
                    require(bounds.outWidth > 0 && bounds.outHeight > 0)
                    var sample = 1
                    while (bounds.outWidth / sample > width * 2 || bounds.outHeight / sample > height * 2) sample *= 2
                    val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample }) ?: error("decode failed")
                    bitmap = decoded
                    val ratio = min(1.0, min(width.toDouble() / decoded.width, height.toDouble() / decoded.height))
                    val resized = Bitmap.createScaledBitmap(decoded, max(1, (decoded.width * ratio).toInt()), max(1, (decoded.height * ratio).toInt()), true)
                    scaled = resized
                    @Suppress("DEPRECATION")
                    val format = if (Build.VERSION.SDK_INT >= 30) Bitmap.CompressFormat.WEBP_LOSSY else Bitmap.CompressFormat.WEBP
                    var output = ByteArray(0)
                    for (quality in listOf(82, 70, 58, 46)) {
                        val stream = ByteArrayOutputStream()
                        check(resized.compress(format, quality, stream))
                        output = stream.toByteArray()
                        if (output.size <= target) break
                    }
                    runOnUiThread { result.success(output) }
                } catch (e: Exception) {
                    runOnUiThread { result.error("encode_failed", "Cannot convert image", null) }
                } finally {
                    if (scaled !== bitmap) scaled?.recycle()
                    bitmap?.recycle()
                }
            }.start()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val activity = NotificationChannel(
                "fam_activity",
                "Aktivitas FAM",
                NotificationManager.IMPORTANCE_HIGH,
            )
            activity.description = "Balasan dan mention dari komunitas FAM"
            activity.lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            getSystemService(NotificationManager::class.java).createNotificationChannel(activity)
        }
    }
}

/** Only embed a validated YouTube ID. Never load post text or expose a JS bridge. */
private class FamYoutubeView(
    context: Context,
    private val host: MainActivity,
    videoId: String?
) : PlatformView {
    private val player = WebView(context)
    private var fullscreen: Dialog? = null
    private var disposed = false

    init {
        player.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            mediaPlaybackRequiresUserGesture = true
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = android.webkit.WebSettings.MIXED_CONTENT_NEVER_ALLOW
        }
        player.setBackgroundColor(android.graphics.Color.BLACK)
        player.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                if (!request.isForMainFrame) return false
                val uri = request.url
                if (!disposed && request.hasGesture() && uri.scheme == "https" &&
                    uri.host in setOf("www.youtube.com", "youtube.com", "m.youtube.com", "youtu.be")) {
                    try {
                        host.startActivity(Intent(Intent.ACTION_VIEW, uri))
                    } catch (_: android.content.ActivityNotFoundException) { /* keep player open */ }
                }
                return true
            }
        }
        player.webChromeClient = object : WebChromeClient() {
            override fun onShowCustomView(view: View, callback: WebChromeClient.CustomViewCallback) {
                if (disposed || host.isFinishing || host.isDestroyed || fullscreen != null) {
                    callback.onCustomViewHidden()
                    return
                }
                val dialog = Dialog(host, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
                fullscreen = dialog
                dialog.setContentView(view, ViewGroup.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT
                ))
                dialog.setOnDismissListener {
                    if (fullscreen === dialog) fullscreen = null
                    (view.parent as? ViewGroup)?.removeView(view)
                    callback.onCustomViewHidden()
                }
                dialog.show()
            }

            override fun onHideCustomView() {
                fullscreen?.dismiss()
            }
        }
        if (videoId != null && Regex("[A-Za-z0-9_-]{11}").matches(videoId)) {
            val html = """
                <!doctype html><html><head>
                <meta name="viewport" content="width=device-width,initial-scale=1">
                <meta name="referrer" content="strict-origin-when-cross-origin">
                <style>html,body,iframe{margin:0;width:100%;height:100%;display:block;border:0;background:black}</style>
                </head><body><iframe title="YouTube" allowfullscreen
                  allow="encrypted-media; picture-in-picture; fullscreen"
                  src="https://www.youtube-nocookie.com/embed/$videoId?autoplay=0&amp;playsinline=1">
                </iframe></body></html>
            """.trimIndent()
            player.loadDataWithBaseURL("https://${host.packageName}/", html, "text/html", "UTF-8", null)
        }
    }

    override fun getView(): View = player

    override fun dispose() {
        if (disposed) return
        disposed = true
        fullscreen?.dismiss()
        player.stopLoading()
        player.webChromeClient = null
        (player.parent as? ViewGroup)?.removeView(player)
        player.destroy()
    }
}
