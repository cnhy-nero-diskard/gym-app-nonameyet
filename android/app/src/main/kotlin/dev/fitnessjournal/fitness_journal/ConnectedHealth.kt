package dev.fitnessjournal.fitness_journal

import android.content.Context
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.time.Duration
import java.time.Instant
import kotlin.reflect.KClass

class ConnectedHealth(private val activity: MainActivity) : MethodChannel.MethodCallHandler {
    private val prefs = activity.getSharedPreferences("health_consent", Context.MODE_PRIVATE)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val exercise = HealthPermission.getReadPermission(ExerciseSessionRecord::class)
    private val pulse = HealthPermission.getReadPermission(HeartRateRecord::class)
    private var pending: MethodChannel.Result? = null
    private val launcher = activity.registerForActivityResult(PermissionController.createRequestPermissionResultContract()) {
        pending?.success(null)
        pending = null
    }

    fun close() { scope.cancel() }

    private suspend fun <T: Record> records(client: HealthConnectClient, type: KClass<T>, window: TimeRangeFilter): List<T> {
        val records = mutableListOf<T>()
        var page: String? = null
        do {
            val response = client.readRecords(ReadRecordsRequest(type, window, pageToken = page))
            records.addAll(response.records)
            page = response.pageToken
        } while (page != null)
        return records
    }

    private fun typeLabel(type: Int): String = when(type) {
        ExerciseSessionRecord.EXERCISE_TYPE_BIKING -> "Cycling"
        ExerciseSessionRecord.EXERCISE_TYPE_RUNNING -> "Running"
        ExerciseSessionRecord.EXERCISE_TYPE_WALKING -> "Walking"
        ExerciseSessionRecord.EXERCISE_TYPE_ELLIPTICAL -> "Elliptical"
        ExerciseSessionRecord.EXERCISE_TYPE_STRENGTH_TRAINING -> "Strength training"
        ExerciseSessionRecord.EXERCISE_TYPE_OTHER_WORKOUT -> "Workout"
        else -> "Exercise type $type"
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val owner = call.argument<String>("owner") ?: return result.error("owner", "Account required", null)
        scope.launch {
            try {
                val enabled = prefs.getBoolean("enabled/$owner", false)
                val available = HealthConnectClient.getSdkStatus(activity) == HealthConnectClient.SDK_AVAILABLE
                if (call.method == "enable") {
                    val on = call.argument<Boolean>("value") == true
                    val edit = prefs.edit().putBoolean("enabled/$owner", on)
                    if (on && !enabled) edit.putLong("since/$owner", Instant.now().minus(Duration.ofDays(30)).toEpochMilli())
                    edit.apply()
                    return@launch result.success(null)
                }
                if (!available) {
                    if (call.method == "status") result.success(mapOf("available" to false, "enabled" to enabled, "exercise" to false, "heart" to false))
                    else result.error("unavailable","Health Connect is unavailable on this device",null)
                    return@launch
                }
                val client = HealthConnectClient.getOrCreate(activity)
                val permissions = client.permissionController.getGrantedPermissions()
                when(call.method) {
                    "status" -> result.success(mapOf("available" to true, "enabled" to enabled,
                        "exercise" to (exercise in permissions), "heart" to (pulse in permissions && prefs.getBoolean("heart/$owner", false))))
                    "requestExercise", "requestHeart" -> {
                        if (pending != null) return@launch result.error("busy","Another permission request is open",null)
                        val requested = if (call.method == "requestHeart") pulse else exercise
                        if (requested == pulse) prefs.edit().putBoolean("heart/$owner",true).apply()
                        if (requested in permissions) return@launch result.success(null)
                        pending = result
                        launcher.launch(setOf(requested))
                    }
                    "read" -> {
                        if (!enabled || exercise !in permissions) return@launch result.error("permission","Exercise import is off or access is unavailable",null)
                        val now = Instant.now()
                        val start = Instant.ofEpochMilli(prefs.getLong("since/$owner",now.minus(Duration.ofDays(30)).toEpochMilli()))
                        val window = TimeRangeFilter.between(start,now)
                        val workouts = records(client, ExerciseSessionRecord::class, window).filter { it.endTime <= now }
                        val hasPulse = pulse in permissions && prefs.getBoolean("heart/$owner",false)
                        val hearts = if (hasPulse) records(client, HeartRateRecord::class, window) else emptyList()
                        val rows = workouts.map { w ->
                            val origin = w.metadata.dataOrigin.packageName
                            val samples = hearts.filter { it.metadata.dataOrigin.packageName == origin &&
                                it.startTime <= w.endTime && it.endTime >= w.startTime }
                                .flatMap { it.samples }.filter { it.time >= w.startTime && it.time <= w.endTime }
                                .sortedBy { it.time }.map { mapOf("at" to it.time.toEpochMilli(),"bpm" to it.beatsPerMinute) }
                            mapOf("origin" to origin, "sourceId" to w.metadata.id, "start" to w.startTime.toEpochMilli(),
                                "end" to w.endTime.toEpochMilli(), "type" to w.exerciseType, "title" to w.title,
                                "activity" to typeLabel(w.exerciseType), "samples" to samples,
                                "heartPermitted" to hasPulse)
                        }
                        result.success(rows)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                if (pending === result) pending = null
                result.error("health",error.localizedMessage,null)
            }
        }
    }
}
