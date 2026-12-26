plugins {
    kotlin("jvm") version "2.0.21"
}

group = "dev.logspy"
version = project.findProperty("VERSION_NAME") as String? ?: "0.1.0"

repositories {
    mavenCentral()
}

dependencies {
    compileOnly("com.squareup.okhttp3:okhttp:4.12.0")
    testImplementation(kotlin("test"))
}

kotlin {
    jvmToolchain(17)
}
