package dev.fitnessjournal.fitness_journal

import android.app.Activity
import android.os.Bundle
import android.widget.TextView

class HealthPrivacyActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        title = "Connected workouts"
        setContentView(TextView(this).apply {
            setPadding(40, 64, 40, 40)
            textSize = 18f
            text = "With your permission, Workout journal reads completed exercise sessions and stores them in your private Firebase-backed history. Heart-rate access is optional. You can turn off imports in Connected workouts and remove individual records from History."
        })
    }
}
