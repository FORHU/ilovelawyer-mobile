plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}


// Inject the Play upload key from the build environment. A local release
// without a key stays unsigned so it can be inspected before handoff.
val uploadSigning = listOf(
    "ANDROID_UPLOAD_STORE_FILE", "ANDROID_UPLOAD_STORE_PASSWORD",
    "ANDROID_UPLOAD_KEY_ALIAS", "ANDROID_UPLOAD_KEY_PASSWORD",
).associateWith { providers.environmentVariable(it).orNull?.takeIf(String::isNotBlank) }
if (uploadSigning.values.any { it != null } && uploadSigning.values.any { it == null }) {
    throw GradleException("Incomplete Android upload signing configuration. See README.md.")
}

android {
    namespace = "com.ilovelawyer.ilovelawyer_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.ilovelawyer.ilovelawyer_mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (uploadSigning.values.all { it != null }) {
            create("upload") {
                storeFile = file(uploadSigning.getValue("ANDROID_UPLOAD_STORE_FILE")!!)
                storePassword = uploadSigning.getValue("ANDROID_UPLOAD_STORE_PASSWORD")
                keyAlias = uploadSigning.getValue("ANDROID_UPLOAD_KEY_ALIAS")
                keyPassword = uploadSigning.getValue("ANDROID_UPLOAD_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("upload")
        }
    }
}

flutter {
    source = "../.."
}
