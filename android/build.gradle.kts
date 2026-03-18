plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

group = "com.justarduino.link"
version = "1.0"

android {
    namespace = "com.justarduino.link"
    compileSdk = 34

    defaultConfig {
        minSdk = 21
        
        consumerProguardFiles("consumer-rules.pro")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    buildTypes {
        release {
            isMinifyEnabled = false
        }
    }
}

dependencies {
    implementation("org.jetbrains.kotlin:kotlin-stdlib:1.9.0")
}
