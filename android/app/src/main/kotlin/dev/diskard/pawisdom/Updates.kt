package dev.diskard.pawisdom

import java.io.File
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class Updates(private val activity: MainActivity) : MethodChannel.MethodCallHandler {
    private val directory get() = File(activity.cacheDir, "updates")
    private val archive get() = File(directory, "update.apk")
    private val preferences by lazy { activity.getSharedPreferences("updates", 0) }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "cleanup" -> {
                    directory.deleteRecursively()
                    result.success(null)
                }
                "target" -> {
                    directory.mkdirs()
                    result.success(archive.absolutePath)
                }
                "state" -> result.success(mapOf(
                    "installed" to BuildConfig.VERSION_CODE,
                    "attempt" to preferences.getLong("attempt", 0),
                    "skip" to preferences.getLong("skip", 0),
                ))
                "attempt", "skip" -> {
                    persistPreferences(preferences.edit().putLong(call.method, (call.arguments as Number).toLong()))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            result.error("update", "Could not access update settings", null)
        }
    }
}
