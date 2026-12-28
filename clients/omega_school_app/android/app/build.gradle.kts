import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.omega.school.omega_school_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.omega.school.omega_school_app"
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

    val signingFile = rootProject.file("key.properties")
    val ciStore = System.getenv("OMEGA_ANDROID_STORE")
    if (ciStore != null || signingFile.isFile) {
        val keys = Properties()
        if (ciStore != null) {
            keys.setProperty("storeFile", ciStore)
            keys.setProperty("storePassword", System.getenv("STORE_PASSWORD"))
            keys.setProperty("keyAlias", System.getenv("KEY_ALIAS"))
            keys.setProperty("keyPassword", System.getenv("KEY_PASSWORD"))
        } else {
            signingFile.inputStream().use { keys.load(it) }
        }
        signingConfigs {
            create("schoolRelease") {
                storeFile = rootProject.file(keys.getProperty("storeFile"))
                storePassword = keys.getProperty("storePassword")
                keyAlias = keys.getProperty("keyAlias")
                keyPassword = keys.getProperty("keyPassword")
            }
        }
        buildTypes.getByName("release").signingConfig = signingConfigs.getByName("schoolRelease")
    } else {
        tasks.configureEach {
            if (name == "packageRelease" || name == "signReleaseBundle") {
                doFirst { error("Configure android/key.properties before release packaging.") }
            }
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

dependencies {
    implementation("com.google.mlkit:digital-ink-recognition:18.1.0")
}
