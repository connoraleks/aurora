package live.bookworms.app.usage

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import kotlin.coroutines.EmptyCoroutineContext
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.ME
import live.bookworms.rules.CrashReport
import live.bookworms.rules.Screen
import live.bookworms.rules.Signal
import live.bookworms.rules.Usage
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** Once, by hand: whether the two services take what the app sends. Never merged. */
@RunWith(RobolectricTestRunner::class)
class LiveTrialTest {
    private val store = ApplicationProvider.getApplicationContext<Context>().getSharedPreferences("usage", Context.MODE_PRIVATE)
    private val facts = Usage.Facts("0.0", "1", "GitHub trial", "16")

    /** As [WebPost], and then says what was answered. */
    private val out = Post { url, type, body ->
        println("TRIAL real way out: ${WebPost.send(url, type, body)}")
        // The same again (Sentry drops a second one with the same id), to read the answer.
        val line = URL(url).openConnection() as HttpURLConnection
        line.requestMethod = "POST"
        line.doOutput = true
        line.setRequestProperty("Content-Type", type)
        line.setRequestProperty("User-Agent", "BookWorms")
        line.outputStream.use { it.write(body.encodeToByteArray()) }
        val said = (if (line.responseCode < 400) line.inputStream else line.errorStream)?.bufferedReader()?.readText()
        println("TRIAL ${line.url.host} answered ${line.responseCode} $said ${line.getHeaderField("x-sentry-error").orEmpty()} to $body")
        true
    }

    @Test fun trial() {
        val before = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { _, _ -> }
        try {
            val folder = File.createTempFile("reports", "").also { it.delete() }
            var noted = ""
            fun open(scope: CoroutineScope, ends: List<Ended> = emptyList()) = CrashReports(folder, store, out, scope, facts, "arm64-v8a", "test", { ends }, { noted = it }, turns = EmptyCoroutineContext)
            runBlocking {
                val app = open(this)
                app.start()
                app.on(Screen.Library, "unfolded")
                app.fault("BackendError", "500 trial")
            }
            Thread.getDefaultUncaughtExceptionHandler()!!.uncaughtException(Thread.currentThread(), IllegalStateException("This may not be seen", RuntimeException("nor this")))
            runBlocking { open(this, listOf(Ended(System.currentTimeMillis() + 1, CrashReport.End.entries.first(), 0, noted))).start() }
            runBlocking(Dispatchers.Unconfined) {
                val follows = object : Follows { override fun switched(on: Boolean?) = Unit; override fun on(screen: Screen, layout: String) = Unit }
                val stats = UsageStats(store, out, this, facts, { Usage.Now("phone", "night", "L") }, test = true, ask = { true }, follows = follows)
                stats.entered(ME, null)
                stats.on(Screen.Home)
                stats.count(Signal.errorShown(Screen.Home))
            }
        } finally {
            Thread.setDefaultUncaughtExceptionHandler(before)
        }
    }
}
