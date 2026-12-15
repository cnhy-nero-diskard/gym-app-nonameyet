package dev.diskard.pawisdom

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Device-level support for the Firebase connection: where its record lives. */
class Connection(private val activity: MainActivity) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // Android excludes this folder from backup and device transfer.
            "recordDirectory" -> result.success(activity.noBackupFilesDir.absolutePath)
            else -> result.notImplemented()
        }
    }
}
