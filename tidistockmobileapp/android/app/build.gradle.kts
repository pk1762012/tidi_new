plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
}

import java.util.Properties
import java.io.FileInputStream

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

// Meta (Facebook) App Events for the "Tidi" Meta app. The app id is public;
// the client token is kept out of git in android/meta.properties
// (metaClientToken=...) or the META_CLIENT_TOKEN env var (CI). It is still
// shipped inside the app, as Meta intends; it is only kept out of the repo.
val metaAppId = "1737044341053072"
val metaProperties = Properties()
rootProject.file("meta.properties").takeIf { it.exists() }?.let {
    metaProperties.load(FileInputStream(it))
}
val metaClientToken: String =
    (metaProperties["metaClientToken"] as String?)?.trim()
        ?: System.getenv("META_CLIENT_TOKEN")?.trim()
        ?: ""
gradle.taskGraph.whenReady {
    val releasing = allTasks.any { it.name.contains("Release") && it.project == project }
    if (releasing && !Regex("^[0-9a-f]{32}$").matches(metaClientToken)) {
        throw GradleException(
            "Meta client token missing: put metaClientToken=<token> in android/meta.properties")
    }
}

android {
    namespace = "com.tidi.tidistockmobileapp"
    // Pin the Play-required Android 16 toolchain level instead of inheriting
    // a potentially older Flutter SDK default in a local or CI release build.
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = keystoreProperties["storeFile"]?.let { file(it as String) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    defaultConfig {
        applicationId = "com.tidi.tidistockmobileapp"
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        resValue("string", "facebook_app_id", metaAppId)
        resValue("string", "facebook_client_token", metaClientToken)
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

flutter {
    source = "../.."
}

// razorpay_flutter declares dynamic Android artifacts. Lock the release graph
// to the verified SDK set so a future build cannot silently pick up an older
// (or otherwise different) transitive payment dependency.
configurations.configureEach {
    resolutionStrategy {
        force(
            "com.razorpay:checkout:1.6.41",
            "com.razorpay:standard-core:1.7.17",
            "com.razorpay:core:1.0.18",
        )
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
