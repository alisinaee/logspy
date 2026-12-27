package dev.logspy

import java.util.concurrent.CopyOnWriteArrayList

enum class LogSpyLevel(val wireName: String) {
    DEBUG("debug"),
    LOG("log"),
    INFO("info"),
    WARN("warn"),
    ERROR("error"),
}

data class LogSpyEntry(
    val level: LogSpyLevel,
    val message: String,
    val tag: String? = null,
    val route: String = "",
    val timeMs: Long = System.currentTimeMillis(),
)

/**
 * Core Kotlin / Android native client entry point for LOGSPY.
 */
object LogSpy {
    @Volatile
    var config: LogSpyConfig? = null
        private set

    private val entries = CopyOnWriteArrayList<LogSpyEntry>()
    private var previousExceptionHandler: Thread.UncaughtExceptionHandler? = null

    val isEnabled: Boolean
        get() = config?.let { it.enabled && it.server.isNotBlank() } == true

    fun start(config: LogSpyConfig) {
        if (!config.enabled || config.server.isBlank()) {
            this.config = null
            return
        }
        this.config = config
        installUncaughtHandler()
    }

    fun stop() {
        config = null
        previousExceptionHandler?.let { Thread.setDefaultUncaughtExceptionHandler(it) }
        previousExceptionHandler = null
    }

    fun log(message: String, level: LogSpyLevel = LogSpyLevel.LOG, tag: String? = null, route: String = "") {
        if (!isEnabled) return
        val safe = LogSpyScrubber.redactText(message)
        entries.add(LogSpyEntry(level = level, message = safe, tag = tag, route = route))
        while (entries.size > 5000) {
            entries.removeAt(0)
        }
    }

    fun recordNetwork(
        method: String,
        url: String,
        status: Int,
        durationMs: Long,
        headers: Map<String, String> = emptyMap(),
        error: String? = null,
    ) {
        if (!isEnabled) return
        val safeHeaders = LogSpyScrubber.redactHeaders(headers, config?.redactHeaders ?: LogSpyScrubber.DEFAULT_HEADERS)
        val suffix = error?.let { " — $it" } ?: ""
        log(
            message = "${method.uppercase()} $status $url (${durationMs}ms) headers=$safeHeaders$suffix",
            level = if (status == 0 || status >= 400 || error != null) LogSpyLevel.ERROR else LogSpyLevel.INFO,
            tag = "network",
        )
    }

    fun snapshot(): List<LogSpyEntry> = entries.toList()

    private fun installUncaughtHandler() {
        val current = Thread.getDefaultUncaughtExceptionHandler()
        previousExceptionHandler = current
        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            log(
                message = "Uncaught on ${thread.name}: ${throwable.stackTraceToString()}",
                level = LogSpyLevel.ERROR,
                tag = "crash",
            )
            current?.uncaughtException(thread, throwable)
        }
    }
}
