package live.bookworms.app.usage

import java.net.HttpURLConnection
import java.net.URL
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

fun interface Post {
    /** Whether any answer came. A no is one too: the same again would get the same. */
    suspend fun send(url: String, type: String, body: String): Boolean
}

/** For a copy that isn't from a store. */
object NoPost : Post {
    override suspend fun send(url: String, type: String, body: String) = true
}

/** Apart from the service's own connection, so nothing of the sign-in can come along. */
object WebPost : Post {
    override suspend fun send(url: String, type: String, body: String): Boolean = withContext(Dispatchers.IO) {
        try {
            val line = URL(url).openConnection() as HttpURLConnection
            try {
                line.requestMethod = "POST"
                line.connectTimeout = 15_000
                line.readTimeout = 15_000
                line.instanceFollowRedirects = false
                line.useCaches = false
                line.doOutput = true
                line.setRequestProperty("Content-Type", type)
                // Android's own names the phone and its build.
                line.setRequestProperty("User-Agent", "BookWorms")
                line.outputStream.use { it.write(body.encodeToByteArray()) }
                line.responseCode > 0
            } finally {
                line.disconnect()
            }
        } catch (_: Exception) {
            // Whatever it is: what only says how the app does may not bring it down.
            false
        }
    }
}
