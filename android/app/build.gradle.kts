import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android Gradle plugin (Kotlin is built in).
    id("dev.flutter.flutter-gradle-plugin")
}

// Apply Firebase Google Services only when google-services.json is present,
// so fresh clones with Firebase disabled can build Android without a dummy file.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}


// Load keystore properties for release signing
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

// Read APP_NAME from .env file
fun readAppNameFromEnv(): String {
    val envFile = rootProject.file("../.env")
    if (envFile.exists()) {
        envFile.readLines().forEach { line ->
            if (line.startsWith("APP_NAME=")) {
                val value = line.substringAfter("APP_NAME=").trim()
                // Remove surrounding quotes if present
                return value.trim('"', '\'')
            }
        }
    }
    return "Super App" // Default fallback
}

val appNameFromEnv = readAppNameFromEnv()

android {
    namespace = "id.carik.superapp_demo"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Enable core library desugaring for flutter_local_notifications
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    buildFeatures {
        // AGP 9 disables resValues by default; required for resValue("string", "app_name", ...)
        resValues = true
    }

    androidResources {
        // Default AGP pattern contains ".*", which drops dot-files from the APK assets.
        // Since Flutter 3.50 flutter_assets is merged by AGP like any other assets source,
        // so flutter_assets/.env gets dropped, dotenv.load() fails and the app never leaves
        // the native splash. Same as the default, minus ".*" and "<dir>_*".
        ignoreAssetsPattern = "!.svn:!.git:!.ds_store:!*.scc:!CVS:!thumbs.db:!picasa.ini:!*~"
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "id.carik.superapp_demo"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // Required for flutter_local_notifications
        multiDexEnabled = true

        // Set app_name from .env APP_NAME value
        resValue("string", "app_name", appNameFromEnv)
    }

    signingConfigs {
        // Debug signing configuration - uses custom debug.keystore from keystores folder
        getByName("debug") {

            // default key store
            // read readme to generate debug keystore
            keyAlias = "androiddebugkey"
            keyPassword = "android"
            storeFile = rootProject.file("keystores/debug.keystore")
            storePassword = "android"

            // if (keystorePropertiesFile.exists() && keystoreProperties.containsKey("debugStoreFile")) {
            //     keyAlias = keystoreProperties["debugKeyAlias"] as String
            //     keyPassword = keystoreProperties["debugKeyPassword"] as String
            //     storeFile = rootProject.file(keystoreProperties["debugStoreFile"] as String)
            //     storePassword = keystoreProperties["debugStorePassword"] as String
            // }
        }
        // Release signing configuration
        create("release") {
            if (keystorePropertiesFile.exists() && keystoreProperties.containsKey("storeFile")) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = rootProject.file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        debug {
            signingConfig = signingConfigs.getByName("debug")
        }
        release {
            // Sign with the release key when android/key.properties exists. When it
            // does not, release artifacts are rejected by the task-graph check below
            // instead of silently falling back to the debug key: a release signed
            // with the well-known debug credentials is easy to ship by accident and
            // the Play Store keeps the first signature a package ever gets.
            if (keystorePropertiesFile.exists()) {
                signingConfig = signingConfigs.getByName("release")
            }

            // Enable R8 shrinking to reduce APK size
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

// Fail fast when a release artifact is requested without android/key.properties.
// Checked on the task graph — not at configuration time — so debug builds, tests,
// and IDE sync keep working on machines that only have the debug key.
gradle.taskGraph.whenReady {
    val buildsReleaseArtifact = allTasks.any { task ->
        task.name.matches(Regex("(assemble|bundle).*Release"))
    }
    if (buildsReleaseArtifact && !keystorePropertiesFile.exists()) {
        throw GradleException(
            "Release builds require android/key.properties, but none was found at " +
                "${keystorePropertiesFile.absolutePath}. Copy android/key.properties.example " +
                "to android/key.properties and set storePassword, keyPassword, keyAlias, and " +
                "storeFile (see docs/Release.md and docs/Keystore.md). Release artifacts are " +
                "no longer signed with the debug key as a fallback."
        )
    }
}

dependencies {
    // Core library desugaring for Java 8+ APIs on older Android versions
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11
    }
}

flutter {
    source = "../.."
}
