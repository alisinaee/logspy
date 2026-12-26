package dev.logspy

data class LogSpyConfig(
    val enabled: Boolean,
    val server: String,
    val project: String = "default",
    val ssl: Boolean = false,
    val secret: String? = null,
    val ingestKey: String? = null,
    val title: String? = null,
    val redactHeaders: Set<String> = LogSpyScrubber.DEFAULT_HEADERS,
    val redactBodyKeys: Set<String> = LogSpyScrubber.DEFAULT_KEYS,
    val maxBodyBytes: Int = 2 * 1024 * 1024,
)
