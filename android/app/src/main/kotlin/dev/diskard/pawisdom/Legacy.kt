package dev.diskard.pawisdom

import android.app.AlarmManager
import android.content.Context
import android.content.SharedPreferences
import android.os.Build
import java.io.File

internal class PreferencePersistenceException : IllegalStateException(
    "Could not durably save device settings",
)

internal fun persistPreferences(edit: SharedPreferences.Editor) {
    if (!edit.commit()) throw PreferencePersistenceException()
}

/**
 * State a personal build left on the device: Firebase Auth or Firestore persistence, or native
 * preferences keyed by UID alone. A public build only checks that it exists; a transition build
 * scopes it to the project it migrates.
 */
object Legacy {
    private const val authStore = "com.google.firebase.auth.api.Store."
    private const val authUser = "com.google.firebase.auth.FIREBASE_USER"

    /** Whether [key] is "<name>/<uid>", without a project. */
    fun unscoped(key: String): Boolean {
        val owner = key.substringAfter('/', "")
        return owner.isNotEmpty() && '/' !in owner
    }

    /** Whether the device holds legacy state. Looks at file names and keys only, never values. */
    fun present(context: Context): Boolean {
        val databases = context.getDatabasePath("probe").parentFile?.list().orEmpty()
        if (databases.any { it.startsWith("firestore.") }) return true
        val signedIn = File(context.applicationInfo.dataDir, "shared_prefs").list().orEmpty()
            .filter { it.startsWith(authStore) && it.endsWith(".xml") }
            .any { context.getSharedPreferences(it.removeSuffix(".xml"), Context.MODE_PRIVATE).contains(authUser) }
        if (signedIn) return true
        return Connection.scopedPreferences.any { file ->
            context.getSharedPreferences(file, Context.MODE_PRIVATE).all.keys.any(::unscoped)
        }
    }

    /** Moves "<name>/<uid>" preferences to "<name>/<project>/<uid>". Safe to repeat. */
    fun tag(context: Context, project: String) {
        // A running rest timer gets its new alarm before its keys move, so process death
        // between the steps never loses it. The old alarm finds no deadline and stays quiet.
        val now = System.currentTimeMillis()
        val running = context.getSharedPreferences("rest", Context.MODE_PRIVATE).all
            .filter { (key, value) -> key.startsWith("deadline/") && unscoped(key) && value is Long && value > now }
            .map { (key, value) -> key.removePrefix("deadline/") to value as Long }
        val alarms = context.getSystemService(AlarmManager::class.java)
        for ((uid, deadline) in running) {
            val pending = RestTimer.alarm(context, "$project/$uid", deadline)
            if (Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()) {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, pending)
            } else {
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, pending)
            }
        }
        for (file in Connection.scopedPreferences) {
            val prefs = context.getSharedPreferences(file, Context.MODE_PRIVATE)
            val edit = prefs.edit()
            for ((key, value) in prefs.all) {
                if (!unscoped(key)) continue
                val scoped = key.replaceFirst("/", "/$project/")
                if (!prefs.contains(scoped)) put(edit, scoped, value)
                edit.remove(key)
            }
            persistPreferences(edit)
        }
        for ((uid, deadline) in running) alarms.cancel(RestTimer.alarm(context, uid, deadline))
    }

    private fun put(edit: SharedPreferences.Editor, key: String, value: Any?) {
        when (value) {
            is Boolean -> edit.putBoolean(key, value)
            is Int -> edit.putInt(key, value)
            is Long -> edit.putLong(key, value)
            is Float -> edit.putFloat(key, value)
            is String -> edit.putString(key, value)
            is Set<*> -> edit.putStringSet(key, value.filterIsInstance<String>().toSet())
        }
    }
}
