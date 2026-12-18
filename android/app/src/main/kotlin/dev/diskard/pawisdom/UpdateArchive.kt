package dev.diskard.pawisdom

import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import com.android.apksig.ApkVerifier
import java.io.File

private const val application = "dev.diskard.pawisdom"

@Suppress("DEPRECATION")
internal fun PackageInfo.code(): Long =
    if (Build.VERSION.SDK_INT >= 28) longVersionCode else versionCode.toLong()

@Suppress("DEPRECATION")
internal fun installedSigner(pm: PackageManager): ByteArray {
    val signers = if (Build.VERSION.SDK_INT >= 28) {
        pm.getPackageInfo(application, PackageManager.GET_SIGNING_CERTIFICATES)
            .signingInfo!!.apkContentsSigners
    } else {
        pm.getPackageInfo(application, PackageManager.GET_SIGNATURES).signatures!!
    }
    return signers.single().toByteArray()
}

internal fun verifyUpdate(
    pm: PackageManager,
    archive: File,
    version: String,
    code: Int,
    installed: Long = BuildConfig.VERSION_CODE.toLong(),
    signer: ByteArray = installedSigner(pm),
) {
    require(code > installed)
    // Package parsing alone does not authenticate the archive contents.
    val result = ApkVerifier.Builder(archive)
        .setMinCheckedPlatformVersion(Build.VERSION.SDK_INT)
        .setMaxCheckedPlatformVersion(Build.VERSION.SDK_INT)
        .build().verify()
    require(result.isVerified && (result.isVerifiedUsingV2Scheme || result.isVerifiedUsingV3Scheme ||
        result.isVerifiedUsingV31Scheme))
    require(result.signerCertificates.single().encoded.contentEquals(signer))
    val info = requireNotNull(pm.getPackageArchiveInfo(archive.absolutePath, 0))
    require(info.packageName == application && info.versionName == version && info.code() == code.toLong())
}
