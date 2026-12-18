import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing reads an uncommitted key.properties: android/key.properties, or the file
// named by PAWISDOM_KEY_PROPERTIES (CI writes one to a temporary folder). Release builds
// fail when it is incomplete; they never fall back to the debug key. See docs/release.md.
val keyPropertiesFile: File =
    System.getenv("PAWISDOM_KEY_PROPERTIES")?.takeIf { it.isNotBlank() }?.let { file(it) }
        ?: rootProject.file("key.properties")
val keyProperties = Properties().apply {
    if (keyPropertiesFile.isFile) keyPropertiesFile.inputStream().use { load(it) }
}
fun signingValue(name: String): String? = keyProperties.getProperty(name)?.trim()?.takeIf { it.isNotEmpty() }
val releaseStoreFile: File? = signingValue("storeFile")?.let { path ->
    when {
        path.startsWith("~/") -> File(System.getProperty("user.home"), path.substring(2))
        File(path).isAbsolute -> File(path)
        else -> File(keyPropertiesFile.absoluteFile.parentFile, path)
    }
}
val missingSigningValues = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
    .filter { signingValue(it) == null }
val releaseSigningProblem: String? = when {
    !keyPropertiesFile.isFile -> "no signing properties file at ${keyPropertiesFile.absolutePath}"
    missingSigningValues.isNotEmpty() ->
        "${keyPropertiesFile.absolutePath} has no value for ${missingSigningValues.joinToString()}"
    releaseStoreFile?.isFile != true -> "keystore not found at ${releaseStoreFile?.absolutePath}"
    else -> null
}

android {
    buildFeatures { buildConfig = true }
    namespace = "dev.diskard.pawisdom"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Final; the release key and Firebase registrations depend on it (app-identity spec).
        applicationId = "dev.diskard.pawisdom"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseSigningProblem == null) {
            create("release") {
                storeFile = releaseStoreFile
                storePassword = signingValue("storePassword")
                keyAlias = signingValue("keyAlias")
                keyPassword = signingValue("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // No debug fallback: without the release key, checkReleaseSigning stops the build.
            signingConfig = if (releaseSigningProblem == null) signingConfigs.getByName("release") else null
        }
    }
}

val checkReleaseSigning = tasks.register("checkReleaseSigning") {
    description = "Fails a release build that has no complete release signing configuration."
    val problem = releaseSigningProblem
    doLast {
        if (problem != null) {
            throw GradleException(
                "Release signing is not configured: $problem. " +
                    "Create the release key with tool/create_release_key.sh, then point " +
                    "android/key.properties or PAWISDOM_KEY_PROPERTIES at it (docs/release.md).",
            )
        }
    }
}
tasks.configureEach {
    if (name == "preReleaseBuild") dependsOn(checkReleaseSigning)
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("com.android.tools.build:apksig:9.5.3")
    implementation("androidx.health.connect:connect-client:1.1.0")
    androidTestImplementation("androidx.test:runner:1.3.0")
    androidTestImplementation("androidx.test.ext:junit:1.1.2")
    androidTestImplementation("junit:junit:4.12")
}
