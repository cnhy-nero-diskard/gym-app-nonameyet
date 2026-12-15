package dev.diskard.pawisdom

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

private const val channel = "rest_complete"
private const val notificationId = 1

class RestReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val owner = intent.getStringExtra("owner") ?: return
        val prefs = context.getSharedPreferences("rest", Context.MODE_PRIVATE)
        if (prefs.getLong("deadline/$owner", 0) != intent.getLongExtra("deadline", -1)) return
        val manager = context.getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) return
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val open = PendingIntent.getActivity(context, 0, launch, PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, channel)
            else @Suppress("DEPRECATION") Notification.Builder(context)
        manager.notify(notificationId, builder.setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("Rest complete").setContentText("Time for your next set.")
            .setContentIntent(open).setAutoCancel(true).build())
    }
}

class RestTimer(private val activity: MainActivity) : MethodChannel.MethodCallHandler {
    companion object {
        fun alarm(context: Context, owner: String, deadline: Long): PendingIntent {
            val intent = Intent(context, RestReceiver::class.java)
                .setData(Uri.Builder().scheme("fitness-rest").authority("timer").appendPath(owner).build())
                .putExtra("owner", owner).putExtra("deadline", deadline)
            return PendingIntent.getBroadcast(context, 0, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }

        /** Cancels the rest alarms of every account in [project]. */
        fun cancelProject(context: Context, project: String) {
            val prefs = context.getSharedPreferences("rest", Context.MODE_PRIVATE)
            val alarms = context.getSystemService(AlarmManager::class.java)
            val owners = prefs.all.keys.filter { it.startsWith("deadline/$project/") }
                .map { it.removePrefix("deadline/") }
            if (owners.isEmpty()) return
            owners.forEach { alarms.cancel(alarm(context, it, 0)) }
            context.getSystemService(NotificationManager::class.java).cancel(notificationId)
        }
    }

    private val prefs = activity.getSharedPreferences("rest", Context.MODE_PRIVATE)
    private val alarms = activity.getSystemService(AlarmManager::class.java)
    private val notifications = activity.getSystemService(NotificationManager::class.java)

    init {
        if (Build.VERSION.SDK_INT >= 26) {
            notifications.createNotificationChannel(NotificationChannel(
                channel, "Rest completion", NotificationManager.IMPORTANCE_HIGH))
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val owner = Connection.owner(call) ?: return result.error("owner", "Project and account required", null)
        val session = call.argument<String>("session") ?: ""
        val exact = Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()
        try {
            when (call.method) {
                "read" -> Unit
                "access" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 35)
                    } else if (Build.VERSION.SDK_INT >= 31 && !exact) {
                        activity.startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                            Uri.parse("package:${activity.packageName}")))
                    } else {
                        activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:${activity.packageName}")))
                    }
                }
                "duration" -> prefs.edit().putInt("duration/$owner",
                    (call.argument<Int>("seconds") ?: 90).coerceIn(1, 3600)).apply()
                "schedule", "clear" -> {
                    val deadline = (call.argument<Number>("deadline")?.toLong() ?: 0L)
                    val pending = alarm(activity, owner, deadline)
                    alarms.cancel(pending)
                    notifications.cancel(notificationId)
                    prefs.edit().putString("session/$owner", session)
                        .putLong("deadline/$owner", deadline).apply()
                    if (deadline > 0 && notifications.areNotificationsEnabled()) {
                        if (exact) alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, pending)
                        else alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, pending)
                    }
                }
                else -> return result.notImplemented()
            }
            val enabled = notifications.areNotificationsEnabled() && (Build.VERSION.SDK_INT < 26 ||
                notifications.getNotificationChannel(channel).importance != NotificationManager.IMPORTANCE_NONE)
            result.success(mapOf("seconds" to prefs.getInt("duration/$owner", 90),
                "deadline" to if (prefs.getString("session/$owner", "") == session) prefs.getLong("deadline/$owner", 0) else 0L,
                "alerts" to enabled, "exact" to exact))
        } catch (error: RuntimeException) {
            result.error("rest", error.localizedMessage, null)
        }
    }
}
