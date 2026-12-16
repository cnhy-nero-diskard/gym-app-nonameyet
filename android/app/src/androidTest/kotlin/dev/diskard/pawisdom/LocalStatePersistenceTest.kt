package dev.diskard.pawisdom

import android.content.ContextWrapper
import android.content.SharedPreferences
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class LocalStatePersistenceTest {
    @Test
    fun testFailedMigrationCommitKeepsLegacyKeysForFreshProcessRetry() {
        val current = FakePreferences(
            mapOf("enabled/uid" to true),
            failNextCommit = true,
        )
        val context = FakeContext(mapOf("health_consent" to current))

        assertPersistenceFailure {
            Legacy.tag(context, "demo-project")
        }
        assertTrue(current.all.containsKey("enabled/demo-project/uid"))
        assertTrue(current.durable.containsKey("enabled/uid"))
        assertFalse(current.durable.containsKey("enabled/demo-project/uid"))

        val restarted = current.afterRestart()
        Legacy.tag(FakeContext(mapOf("health_consent" to restarted)), "demo-project")
        assertEquals(mapOf("enabled/demo-project/uid" to true), restarted.durable)
    }

    @Test
    fun testFailedCleanupCommitKeepsScopedKeysForFreshProcessRetry() {
        val current = FakePreferences(
            mapOf("enabled/demo-project/uid" to true),
            failNextCommit = true,
        )
        val context = FakeContext(mapOf("health_consent" to current))

        assertPersistenceFailure {
            Connection.clearProjectState(context, "demo-project")
        }
        assertFalse(current.all.containsKey("enabled/demo-project/uid"))
        assertTrue(current.durable.containsKey("enabled/demo-project/uid"))

        val restarted = current.afterRestart()
        Connection.clearProjectState(FakeContext(mapOf("health_consent" to restarted)), "demo-project")
        assertTrue(restarted.durable.isEmpty())
    }

    private fun assertPersistenceFailure(block: () -> Unit) {
        var failed = false
        try {
            block()
        } catch (_: PreferencePersistenceException) {
            failed = true
        }
        assertTrue(failed)
    }
}

/** Models SharedPreferences' in-memory update even when its disk commit fails. */
private class FakePreferences(
    initial: Map<String, Any?> = emptyMap(),
    private var failNextCommit: Boolean = false,
) : SharedPreferences {
    private val values = initial.toMutableMap()
    private val disk = initial.toMutableMap()

    val durable: Map<String, Any?> get() = disk.toMap()

    fun afterRestart() = FakePreferences(disk)

    override fun getAll(): MutableMap<String, *> = values.toMutableMap()
    override fun getString(key: String?, defValue: String?): String? =
        values[key] as? String ?: defValue
    override fun getStringSet(key: String?, defValues: MutableSet<String>?): MutableSet<String>? =
        (values[key] as? Set<*>)?.filterIsInstance<String>()?.toMutableSet() ?: defValues
    override fun getInt(key: String?, defValue: Int): Int = values[key] as? Int ?: defValue
    override fun getLong(key: String?, defValue: Long): Long = values[key] as? Long ?: defValue
    override fun getFloat(key: String?, defValue: Float): Float = values[key] as? Float ?: defValue
    override fun getBoolean(key: String?, defValue: Boolean): Boolean = values[key] as? Boolean ?: defValue
    override fun contains(key: String?): Boolean = values.containsKey(key)
    override fun edit(): SharedPreferences.Editor = Editor()
    override fun registerOnSharedPreferenceChangeListener(
        listener: SharedPreferences.OnSharedPreferenceChangeListener?,
    ) = Unit
    override fun unregisterOnSharedPreferenceChangeListener(
        listener: SharedPreferences.OnSharedPreferenceChangeListener?,
    ) = Unit

    private inner class Editor : SharedPreferences.Editor {
        private val updates = mutableMapOf<String, Any?>()
        private val removals = mutableSetOf<String>()
        private var clearValues = false

        override fun putString(key: String?, value: String?) = put(key, value)
        override fun putStringSet(key: String?, values: MutableSet<String>?) =
            put(key, values?.toSet())
        override fun putInt(key: String?, value: Int) = put(key, value)
        override fun putLong(key: String?, value: Long) = put(key, value)
        override fun putFloat(key: String?, value: Float) = put(key, value)
        override fun putBoolean(key: String?, value: Boolean) = put(key, value)
        override fun remove(key: String?): SharedPreferences.Editor = apply {
            if (key != null) removals += key
        }
        override fun clear(): SharedPreferences.Editor = apply { clearValues = true }

        private fun put(key: String?, value: Any?): SharedPreferences.Editor = apply {
            if (key != null) {
                removals -= key
                updates[key] = value
            }
        }

        override fun commit(): Boolean {
            applyInMemory()
            if (failNextCommit) {
                failNextCommit = false
                return false
            }
            disk.clear()
            disk.putAll(values)
            return true
        }

        override fun apply() {
            commit()
        }

        private fun applyInMemory() {
            if (clearValues) values.clear()
            removals.forEach(values::remove)
            values.putAll(updates)
        }
    }
}

private class FakeContext(
    private val preferences: Map<String, FakePreferences>,
) : ContextWrapper(InstrumentationRegistry.getInstrumentation().targetContext) {
    override fun getSharedPreferences(name: String, mode: Int): SharedPreferences =
        preferences[name] ?: FakePreferences()
}
