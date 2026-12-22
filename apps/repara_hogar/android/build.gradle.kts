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
                // Mismo bytecode que :app para Java en todos los plugins.
                android.compileOptions.sourceCompatibility = JavaVersion.VERSION_17
                android.compileOptions.targetCompatibility = JavaVersion.VERSION_17
            }
    }
    // Con JDK 21 en la CI, Kotlin toma por defecto jvmTarget 21 (el del JDK)
    // en los plugins que no lo fijan (p. ej. firebase_analytics, al que le
    // aplicamos kotlin-android arriba), mientras su Java compila a 17, y
    // Kotlin 2.x aborta por "Inconsistent JVM-target compatibility". Fijamos
    // 17 a nivel de tarea (gana a lo que declare cada plugin) para que Java y
    // Kotlin coincidan siempre, sin desactivar la validación.
    pluginManager.withPlugin("org.jetbrains.kotlin.android") {
        tasks.withType(org.jetbrains.kotlin.gradle.tasks.KotlinCompile::class.java).configureEach {
            compilerOptions.jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
