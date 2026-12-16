package dev.diskard.pawisdom

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Process

/**
 * Restarts Pawisdom in a fresh process. It runs in its own `:restart` process, kills the main
 * process, launches the app again and exits. Firebase can't reliably dispose its default app, so
 * every change of Firebase configuration goes through here.
 */
class RestartActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val main = intent.getIntExtra(EXTRA_PID, -1)
        if (main > 0 && main != Process.myPid()) Process.killProcess(main)
        packageManager.getLaunchIntentForPackage(packageName)?.let {
            startActivity(it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK))
        }
        finish()
        Runtime.getRuntime().exit(0)
    }

    companion object {
        private const val EXTRA_PID = "pid"

        /** Ends the calling process and launches the app in a new one. */
        fun restart(context: Context) {
            context.startActivity(
                Intent(context, RestartActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    .putExtra(EXTRA_PID, Process.myPid()),
            )
        }
    }
}
