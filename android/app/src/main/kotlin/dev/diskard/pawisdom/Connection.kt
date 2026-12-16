package dev.diskard.pawisdom

import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Device-level support for the Firebase connection. */
class Connection(private val activity: MainActivity) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // Android excludes this folder from backup and device transfer.
            "recordDirectory" -> result.success(activity.noBackupFilesDir.absolutePath)
            "restart" -> RestartActivity.restart(activity)
            "legacyState" -> result.success(Legacy.present(activity))
            "tagLegacyState" -> {
                val project = call.argument<String>("project")
                    ?: return result.error("project", "Project required", null)
                try {
                    Legacy.tag(activity, project)
                    result.success(null)
                } catch (_: PreferencePersistenceException) {
                    result.error("persistence", "Could not save migrated device settings", null)
                }
            }
            "clearProjectState" -> {
                val project = call.argument<String>("project")
                    ?: return result.error("project", "Project required", null)
                try {
                    clearProjectState(activity, project)
                    result.success(null)
                } catch (_: PreferencePersistenceException) {
                    result.error("persistence", "Could not clear device settings", null)
                }
            }
            else -> result.notImplemented()
        }
    }

    companion object {
        /** Native preferences that hold per-account state, keyed "<name>/<project>/<uid>". */
        val scopedPreferences = listOf("rest", "health_consent")

        private val scopedOwner = Regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]/[^/]+$")

        /**
         * The calling account's key, "<project>/<uid>". The same UID can exist in another
         * project, and a key without a project belongs to a personal build: never write one.
         */
        fun owner(call: MethodCall): String? =
            call.argument<String>("owner")?.takeIf(scopedOwner::matches)

        /** Removes every native preference of [project]. Safe to repeat. */
        fun clearProjectState(context: Context, project: String) {
            RestTimer.cancelProject(context, project)
            for (file in scopedPreferences) {
                val prefs = context.getSharedPreferences(file, Context.MODE_PRIVATE)
                val edit = prefs.edit()
                prefs.all.keys.filter { it.substringAfter('/', "").startsWith("$project/") }
                    .forEach { edit.remove(it) }
                persistPreferences(edit)
            }
        }
    }
}
