import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 正式发布签名：密钥与配置都在项目根目录 keys/ 下（已被 .gitignore 排除，不入库）。
val signingPropertiesFile = rootProject.file("../keys/release.properties")
val signingProperties = Properties()
if (signingPropertiesFile.exists()) {
    FileInputStream(signingPropertiesFile).use { signingProperties.load(it) }
}

android {
    namespace = "com.polyflix.polyflix_player"
    compileSdk = 36
    ndkVersion = "29.0.13113456"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.polyflix.polyflix_player"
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

    signingConfigs {
        create("release") {
            if (signingPropertiesFile.exists()) {
                val storeFileValue = signingProperties.getProperty("storeFile")
                    ?: throw GradleException("keys/release.properties 缺少 storeFile，请重新执行「生成 / 校验正式签名」。")
                storeFile = rootProject.projectDir.parentFile.resolve(storeFileValue)
                storePassword = signingProperties.getProperty("storePassword")
                keyAlias = signingProperties.getProperty("keyAlias")
                keyPassword = signingProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }

    packaging {
        jniLibs {
            // 内置的 llama.cpp 翻译引擎（jniLibs/arm64-v8a/libllama_server.so 及依赖 .so）
            // 必须解压成真实文件放进 nativeLibraryDir 才能被 Process 启动——Android 10+
            // 禁止执行应用数据目录里的二进制，只有原生库目录可执行。
            useLegacyPackaging = true
        }
    }
}

// 发布构建必须带正式签名：缺 keys 时直接拦下，避免悄悄回退成 debug 签名出包。
gradle.taskGraph.whenReady {
    val needsReleaseSigning = allTasks.any { task ->
        task.name.contains("Release") &&
            (task.name.startsWith("assemble") || task.name.startsWith("bundle") || task.name.startsWith("package"))
    }
    if (needsReleaseSigning && !signingPropertiesFile.exists()) {
        throw GradleException(
            "未找到发布签名配置：${signingPropertiesFile.absolutePath}\n" +
                "请在项目 Android 菜单执行「生成 / 校验正式签名」，或从 Andr0id_sign/PolyFlixPlayer 恢复 keys/ 后重试。"
        )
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
