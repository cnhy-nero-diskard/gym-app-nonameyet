package dev.diskard.pawisdom

import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var health: ConnectedHealth? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val messenger = engine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "pawisdom/updates").setMethodCallHandler(Updates(this))
        MethodChannel(messenger, "pawisdom/connection").setMethodCallHandler(Connection(this))
        MethodChannel(messenger, "fitness_journal/rest").setMethodCallHandler(RestTimer(this))
        val channel = MethodChannel(messenger, "fitness_journal/health")
        if (Build.VERSION.SDK_INT >= 28) {
            health = ConnectedHealth(this)
            channel.setMethodCallHandler(health)
        } else {
            channel.setMethodCallHandler { call, result ->
                if (call.method == "status") result.success(mapOf("available" to false, "enabled" to false))
                else result.error("unavailable", "Health Connect requires Android 9 or later", null)
            }
        }
    }

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        health?.close()
        super.cleanUpFlutterEngine(engine)
    }
}
