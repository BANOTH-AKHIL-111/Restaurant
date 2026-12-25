plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    sourceSets.getByName("main").java.srcDir("../../../../packages/shared_services/platform/android")
    signingConfigs {
        if (System.getenv("RESTAURANT_KEYSTORE") != null) create("production") {
            storeFile = file(System.getenv("RESTAURANT_KEYSTORE"))
            storePassword = System.getenv("RESTAURANT_STORE_PASSWORD")
            keyAlias = System.getenv("RESTAURANT_KEY_ALIAS")
            keyPassword = System.getenv("RESTAURANT_KEY_PASSWORD")
        }
    }
    namespace = "com.myrestaurant.owner_app"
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
        applicationId = "com.myrestaurant.owner_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("production")
        }
    }
}

flutter {
    source = "../.."
}
