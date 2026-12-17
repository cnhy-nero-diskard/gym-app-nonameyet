package dev.diskard.pawisdom

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.io.RandomAccessFile
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class UpdateArchiveTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val pm = context.packageManager
    private val apk = File(context.applicationInfo.sourceDir)
    private val version = BuildConfig.VERSION_NAME
    private val code = BuildConfig.VERSION_CODE

    // The installed signed APK stands in for the next build on a device one code behind.
    @Test fun acceptsSignedUpgrade() {
        verifyUpdate(pm, apk, version, code, installed = code - 1L)
    }

    @Test fun rejectsOtherSignerAndMetadata() {
        rejected { verifyUpdate(pm, apk, version, code, code - 1L, byteArrayOf(1)) }
        rejected { verifyUpdate(pm, apk, "wrong", code, code - 1L) }
        rejected { verifyUpdate(pm, apk, version, code + 1) }
        rejected { verifyUpdate(pm, apk, version, code) }
        rejected { verifyUpdate(pm, apk, version, code, code + 1L) }
    }

    @Test fun rejectsSignedInstrumentationPackage() {
        val other = File(instrumentation.context.applicationInfo.sourceDir)
        val info = pm.getPackageArchiveInfo(other.absolutePath, 0)!!
        rejected { verifyUpdate(pm, other, info.versionName.orEmpty(), info.code().toInt(), -1) }
    }

    @Test fun rejectsModifiedSignedBytes() {
        val copy = apk.copyTo(File(context.cacheDir, "tampered.apk"), overwrite = true)
        try {
            RandomAccessFile(copy, "rw").use {
                it.seek(4096)
                val value = it.read()
                it.seek(4096)
                it.write(value xor 1)
            }
            rejected { verifyUpdate(pm, copy, version, code, code - 1L) }
        } finally {
            copy.delete()
        }
    }

    private fun rejected(verify: () -> Unit) {
        try {
            verify()
        } catch (_: IllegalArgumentException) {
            return
        }
        throw AssertionError("Accepted invalid archive")
    }
}
