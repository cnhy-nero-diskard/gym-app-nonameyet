package dev.diskard.pawisdom

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.FileProvider
import androidx.lifecycle.Lifecycle
import java.io.File
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class Updates(private val activity: MainActivity) : MethodChannel.MethodCallHandler {
    private val directory get() = File(activity.cacheDir, "updates")
    private val archive get() = File(directory, "update.apk")
    private val preferences by lazy { activity.getSharedPreferences("updates", 0) }

    private var verifiedCode: Int? = null
    private var verifiedGeneration: Long? = null
    private var generation = 0L
    private var pending: MethodChannel.Result? = null
    private fun allowed() = Build.VERSION.SDK_INT < 26 || activity.packageManager.canRequestPackageInstalls()

    private val permission = activity.registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        pending?.success(allowed())
        pending = null
    }
    private val installer = activity.registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        // A result is never proof of installation. The replacement process checks its code.
        pending?.success(null)
        pending = null
    }

    @Suppress("DEPRECATION")
    private fun launch(result: MethodChannel.Result, settings: Boolean) {
        check(pending == null && activity.lifecycle.currentState == Lifecycle.State.RESUMED)
        if (settings) {
            check(Build.VERSION.SDK_INT >= 26)
            permission.launch(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${activity.packageName}")))
        } else {
            check(allowed())
            check(verifiedGeneration == generation)
            val code = checkNotNull(verifiedCode)
            verifiedCode = null
            verifiedGeneration = null
            val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", archive)
            val intent = Intent(Intent.ACTION_INSTALL_PACKAGE, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                .putExtra(Intent.EXTRA_RETURN_RESULT, true)
            persistPreferences(preferences.edit().putInt("expected", code))
            installer.launch(intent)
        }
        pending = result
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "allowed" -> result.success(allowed())
                "permission" -> launch(result, settings = true)
                "install" -> launch(result, settings = false)
                "startup" -> {
                    generation++
                    verifiedCode = null
                    verifiedGeneration = null
                    val expected = preferences.getInt("expected", 0)
                    directory.deleteRecursively()
                    preferences.edit().remove("expected").apply()
                    result.success(expected > 0 && expected == BuildConfig.VERSION_CODE)
                }
                "verify" -> {
                    val verification = ++generation
                    verifiedCode = null
                    verifiedGeneration = null
                    val version = requireNotNull(call.argument<String>("version"))
                    val code = requireNotNull(call.argument<Int>("code"))
                    Thread {
                        val verified = runCatching {
                            verifyUpdate(activity.packageManager, archive, version, code)
                        }.isSuccess
                        activity.runOnUiThread {
                            if (verification != generation) {
                                result.success(false)
                            } else {
                                if (verified) {
                                    verifiedCode = code
                                    verifiedGeneration = verification
                                } else {
                                    archive.delete()
                                }
                                result.success(verified)
                            }
                        }
                    }.start()
                }
                "cleanup" -> {
                    generation++
                    verifiedCode = null
                    verifiedGeneration = null
                    directory.deleteRecursively()
                    result.success(null)
                }
                "target" -> {
                    generation++
                    verifiedCode = null
                    verifiedGeneration = null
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
