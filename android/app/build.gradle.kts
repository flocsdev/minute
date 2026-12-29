import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing, read from a file that is never committed.
//
// `android/key.properties` is gitignored alongside `*.keystore` and `*.jks`.
// Absent, the release build falls back to the debug keystore so
// `flutter run --release` keeps working during development — and says so at
// build time, because a debug-signed build that reaches a store is rejected
// and a debug-signed build that reaches a user cannot ever be upgraded by a
// properly signed one.
val keystoreProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}
val hasReleaseKeystore = keystoreProperties.getProperty("storeFile") != null

android {
    namespace = "dev.flocs.minute"
    // 37 because permission_handler 13 declares it as a minimum compileSdk in
    // its AAR metadata. Compile-time only: targetSdk below is what opts into
    // new runtime behaviour, and it stays where it was.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.flocs.minute"

        // 30: LiteRT-LM's native library does not load below it
        // (docs/eng/16-litert-lm-plan.md, D8).
        minSdk = 30
        targetSdk = 36

        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // Declares intent: this app targets 64-bit ARM only.
        //
        // Measured caveat — this does NOT by itself produce an arm64-only APK. The
        // Flutter Gradle plugin drives ABI selection and a plain `flutter build apk
        // --release` still packages armeabi-v7a and x86_64 jniLibs from plugin AARs.
        // Ship an app bundle (Play splits per ABI), or `--split-per-abi` /
        // `--target-platform android-arm64` for direct APK distribution.
        // See docs/eng/01-toolchain.md §5.
        ndk {
            abiFilters += listOf("arm64-v8a")
        }
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                // Development only. Loud rather than silent: this is the
                // scaffold default that ships debug-signed builds, and it is on
                // the pre-submission checklist in docs/eng/07-testing.md §7.
                logger.warn(
                    "WARNING: signing the release build with the DEBUG keystore. " +
                        "Create android/key.properties before distributing."
                )
                signingConfigs.getByName("debug")
            }

            // R8 is deliberately off for now. Enabling it against FFI plugins that
            // resolve symbols by name needs keep rules written against a real failure,
            // not guessed. Both are on the pre-submission checklist.
            //
            // isShrinkResources must be set explicitly: AGP 9.1 defaults it on for
            // release, and resource shrinking without code shrinking is a hard error.
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

// No llama.cpp dependency here. Since 0.9.0-dev.12, `llama_cpp_dart`'s
// native-assets build hook extracts libllama.so and its siblings from the AAR
// inside the pub package and Flutter bundles them. Adding the AAR here as well
// puts two copies of every .so into mergeNativeLibs and fails the build.
//
// The hook only *warns* when it skips an ABI, and a missing libllama.so is a
// dlopen error inside the worker isolate long after the build went green. So
// the merged output is checked here, on every build, where the failure names
// the cause.
tasks.matching { it.name.startsWith("merge") && it.name.endsWith("NativeLibs") }
    .configureEach {
        doLast {
            val llama = outputs.files.asFileTree
                .matching { include("**/arm64-v8a/libllama.so") }
                .files
            if (llama.isEmpty()) {
                throw GradleException(
                    "libllama.so for arm64-v8a is missing from $name.\n" +
                        "llama_cpp_dart's build hook skipped it — check its " +
                        "warning in the build log and the hooks.user_defines " +
                        "in pubspec.yaml."
                )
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
