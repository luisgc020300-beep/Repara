allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// AGP 9 + android.builtInKotlin=false (plantilla de Flutter 3.50.1): algunos
// plugins (FlutterFire: storage, analytics, app_check...) solo aplican
// kotlin-android si AGP < 9, y Flutter no lo aplica por ellos porque ve
// "kotlin-android" en el texto de su build.gradle. Sin esto, sus clases Kotlin
// no se compilan (GeneratedPluginRegistrant: cannot find symbol).
subprojects {
    pluginManager.withPlugin("com.android.library") {
        if (file("src/main/kotlin").exists()) {
            pluginManager.apply("org.jetbrains.kotlin.android")
        }
        // Algunos plugins (p. ej. file_picker) compilan contra android-34 y
        // flutter_plugin_android_lifecycle exige compileSdk >= 36.
        extensions.findByType(com.android.build.api.variant.LibraryAndroidComponentsExtension::class.java)
            ?.finalizeDsl { android ->
                if ((android.compileSdk ?: 0) < 36) {
                    android.compileSdk = 36
                }
            }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
