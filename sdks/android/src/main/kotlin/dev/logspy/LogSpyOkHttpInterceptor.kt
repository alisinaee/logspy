package dev.logspy

import okhttp3.Interceptor
import okhttp3.Response

/**
 * Read-only OkHttp [Interceptor] that records requests, status codes, timing,
 * and errors in [LogSpy] without altering requests or responses.
 */
class LogSpyOkHttpInterceptor : Interceptor {
    override fun intercept(chain: Interceptor.Chain): Response {
        val request = chain.request()
        if (!LogSpy.isEnabled) return chain.proceed(request)

        val started = System.nanoTime()
        val headers = request.headers.toMultimap().mapValues { it.value.joinToString(", ") }
        return try {
            val response = chain.proceed(request)
            val durationMs = (System.nanoTime() - started) / 1_000_000L
            LogSpy.recordNetwork(
                method = request.method,
                url = request.url.toString(),
                status = response.code,
                durationMs = durationMs,
                headers = headers,
            )
            response
        } catch (err: Exception) {
            val durationMs = (System.nanoTime() - started) / 1_000_000L
            LogSpy.recordNetwork(
                method = request.method,
                url = request.url.toString(),
                status = 0,
                durationMs = durationMs,
                headers = headers,
                error = err.message ?: err.javaClass.simpleName,
            )
            throw err
        }
    }
}
