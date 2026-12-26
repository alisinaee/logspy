# LOGSPY Kotlin / Android Native SDK

Native Kotlin/Android client skeleton targeting LOGSPY Wire Protocol v1.

## Quick start

```kotlin
LogSpy.start(
    LogSpyConfig(
        enabled = BuildConfig.DEBUG,
        server = "192.168.1.20:6752",
        project = "my-android-app",
        ingestKey = BuildConfig.LOGSPY_INGEST_KEY,
    ),
)

val client = OkHttpClient.Builder()
    .addInterceptor(LogSpyOkHttpInterceptor())
    .build()
```

Version is tracked in `gradle.properties` (`VERSION_NAME=0.1.0`) and checked by `dart run tool/version.dart check`.
