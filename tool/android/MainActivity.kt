package id.alumniconnect.alumni_connect

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.ByteArrayOutputStream
import kotlin.math.min
import kotlin.math.max
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
