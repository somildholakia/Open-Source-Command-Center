plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Firebase configuration is intentionally kept out of source control. Apply
// Google Services only when a developer has supplied the local configuration;
// CI can still compile the app with Firebase gracefully disabled.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

// Only a fully supplied, non-default local signing configuration may sign
// the release variant. No provider is read from the checkout or logged.
val releaseSigningInputs = listOf(
    "OSCC_ANDROID_RELEASE_STORE_FILE",
    "OSCC_ANDROID_RELEASE_STORE_PASSWORD",
    "OSCC_ANDROID_RELEASE_KEY_ALIAS",
    "OSCC_ANDROID_RELEASE_KEY_PASSWORD",
).map { providers.environmentVariable(it).orNull?.takeIf(String::isNotBlank) }
require(releaseSigningInputs.all { it == null } || releaseSigningInputs.all { it != null }) {
    "Provide all four OSCC_ANDROID_RELEASE_* signing variables, or unset all four."
}

android {
    namespace = "com.example.opensource_command_center"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.opensource_command_center"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val releaseSigning = if (releaseSigningInputs.all { it != null }) {
        val storePath = rootProject.file(requireNotNull(releaseSigningInputs[0]))
        val alias = requireNotNull(releaseSigningInputs[2])
        require(storePath.isFile && storePath.canRead()) {
            "The configured Android release keystore is not a readable local file."
        }
        require(!alias.equals("androiddebugkey", ignoreCase = true)) {
            "The Android debug key cannot be used as the release signing alias."
        }
        signingConfigs.create("osccRelease") {
            storeFile = storePath
            storePassword = releaseSigningInputs[1]
            keyAlias = alias
            keyPassword = releaseSigningInputs[3]
        }
    } else {
        null
    }

    buildTypes {
        release {
            // Unsigned when not configured. Never silently use the debug key.
            signingConfig = releaseSigning
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
