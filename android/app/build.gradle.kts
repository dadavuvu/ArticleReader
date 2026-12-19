import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.articlereader"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.articlereader"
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
        manifestPlaceholders["appLabel"] = "ArticleReader"
    }

    // android/key.properties is written by CI from repository secrets.
    // Without it (local builds) the release build falls back to the debug key
    // and the ".debug" id, see debugKeyed() below.
    val keyProps = Properties()
    val keyPropsFile = rootProject.file("key.properties")
    if (keyPropsFile.exists()) keyPropsFile.inputStream().use { keyProps.load(it) }

    signingConfigs {
        if (keyPropsFile.exists()) {
            create("release") {
                storeFile = file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    // Phones already have the release-key app under "app.articlereader". Android
    // refuses to replace it with a debug-key APK ("앱이 설치되지 않았습니다"), and
    // the local versionCode (1) is lower too. So every debug-key build gets its own
    // id and installs beside the real app instead of failing.
    fun com.android.build.api.dsl.ApplicationBuildType.debugKeyed() {
        signingConfig = signingConfigs.getByName("debug")
        applicationIdSuffix = ".debug"
        manifestPlaceholders["appLabel"] = "ArticleReader (디버그)"
    }

    buildTypes {
        getByName("debug") { debugKeyed() }
        // Created by the Flutter plugin as a copy of debug, before this block ran.
        findByName("profile")?.debugKeyed()
        release {
            val releaseKey = signingConfigs.findByName("release")
            if (releaseKey != null) signingConfig = releaseKey else debugKeyed()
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
