plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.mengpolar.gotodo"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.mengpolar.gotodo"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // minSdk 29 (Android 10)：MediaStore 写入公共下载目录无需存储权限，
        // 卸载重装后备份文件仍可被应用检测并恢复。
        minSdk = 29
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        // CI 通过环境变量注入正式签名（GitHub Secrets，密钥不入库）；
        // 本地构建无环境变量时回退 debug 签名，保证 flutter run --release 可用
        if (System.getenv("GOTODO_KEYSTORE") != null) {
            create("gotodoRelease") {
                storeFile = file(System.getenv("GOTODO_KEYSTORE")!!)
                storePassword = System.getenv("GOTODO_STORE_PASSWORD") ?: ""
                keyAlias = System.getenv("GOTODO_KEY_ALIAS") ?: ""
                keyPassword = System.getenv("GOTODO_KEY_PASSWORD") ?: ""
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (System.getenv("GOTODO_KEYSTORE") != null) {
                signingConfigs.getByName("gotodoRelease")
            } else {
                signingConfigs.getByName("debug")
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
