package dev.logspy

object LogSpyScrubber {
    const val REDACTED = "<redacted>"

    val DEFAULT_HEADERS: Set<String> = setOf(
        "authorization",
        "proxy-authorization",
        "cookie",
        "set-cookie",
        "x-api-key",
        "x-auth-token",
        "x-access-token",
        "x-csrf-token",
        "x-xsrf-token",
        "x-session-token",
        "x-session-id",
        "x-logspy-key",
    )

    val DEFAULT_KEYS: Set<String> = setOf(
        "password",
        "passwd",
        "pwd",
        "secret",
        "client_secret",
        "private_key",
        "authorization",
        "cookie",
        "jwt",
        "bearer_token",
        "access_token",
        "refresh_token",
        "id_token",
        "auth_token",
        "session_id",
        "token",
        "api_key",
        "apikey",
        "otp",
        "pin",
        "cvv",
    )

    private val bearerRegex = Regex("""(?i)\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]+""")
    private val jwtRegex = Regex("""\beyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\b""")

    fun redactHeaders(
        headers: Map<String, String>,
        names: Set<String> = DEFAULT_HEADERS,
    ): Map<String, String> {
        val lower = names.map { it.lowercase() }.toSet()
        return headers.mapValues { (k, v) -> if (lower.contains(k.lowercase())) REDACTED else v }
    }

    fun redactText(text: String): String =
        text
            .replace(jwtRegex, REDACTED)
            .replace(bearerRegex) { "${it.groupValues[1]} $REDACTED" }
}
