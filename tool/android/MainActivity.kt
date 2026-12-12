package id.alumniconnect.alumni_connect

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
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
