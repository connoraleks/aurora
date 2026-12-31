package live.bookworms.app.usage

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import java.io.File
import java.time.Instant
import kotlin.coroutines.EmptyCoroutineContext
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import live.bookworms.rules.CrashReport
import live.bookworms.rules.Screen
import live.bookworms.rules.Usage
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What's written down when the app breaks, and when it's sent. */
@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(RobolectricTestRunner::class)
class CrashReportsTest {
    @get:Rule val kept = TemporaryFolder()
    private val folder by lazy { File(kept.root, "reports") }
    private val post = PretendPost()
    private val store = ApplicationProvider.getApplicationContext<Context>().getSharedPreferences("usage", Context.MODE_PRIVATE)
    private var now = Instant.parse("2026-12-31T12:00:00Z")
    private val ends = mutableListOf<Ended>()
    private var noted = ""

    private val before = Thread.getDefaultUncaughtExceptionHandler()
    private val handedOn = mutableListOf<Throwable>()

    @After fun back() = Thread.setDefaultUncaughtExceptionHandler(before)

    /** The app as it opens. The handler that was there only keeps what it's handed. */
    private fun open(environment: String? = "production") = CrashReports(
        folder, store, post, TestScope(UnconfinedTestDispatcher()), Usage.Facts("1.2", "7", "Google Pixel 9", "16"), "arm64-v8a", environment,
        ends = { ends }, note = { noted = it }, now = { now }, turns = EmptyCoroutineContext,
    ).also {
        Thread.setDefaultUncaughtExceptionHandler { _, error -> handedOn += error }
        it.start()
    }

    private fun crash(error: Throwable = IllegalStateException("Couldn't open Beloved")) =
        Thread.getDefaultUncaughtExceptionHandler()!!.uncaughtException(Thread.currentThread(), error)

    private fun files() = folder.listFiles().orEmpty().toList()

    @Test fun `a crash is written down, handed on, and sent the next time`() {
        val error = IllegalStateException("Couldn't open Beloved")
        open().on(Screen.Library, "unfolded")
        crash(error)
        assertSame(error, handedOn.single())
        assertEquals(1, files().size)
        assertEquals(emptyList<Any>(), post.sent)
        open()
        val report = post.bodies.single()
        assertTrue(report, "\"screen\":\"Library\",\"layout\":\"unfolded\"" in report && "IllegalStateException" in report)
        assertFalse("Beloved" in report)
        assertTrue(post.sent.single().first.startsWith("https://o4512658282381312.ingest.us.sentry.io/api/"))
        assertEquals(emptyList<File>(), files())
    }

    @Test fun `without a connection it waits`() {
        open()
        crash()
        post.offline = true
        open()
        assertEquals(1, files().size)
        post.offline = false
        open()
        assertEquals(1, post.sent.size)
        assertEquals(0, files().size)
    }

    @Test fun `a report that was cut off goes, and doesn't stop the others`() {
        folder.mkdirs()
        File(folder, "0-half.json").writeText("{\"event_id\":\"ab")
        open()
        crash()
        open()
        assertEquals(1, post.sent.size)
        assertEquals(0, files().size)
    }

    @Test fun `only the last ten are kept`() {
        post.offline = true
        open()
        repeat(12) {
            now += java.time.Duration.ofSeconds(1)
            crash()
        }
        assertEquals(10, files().size)
        assertEquals(now.toEpochMilli(), files().maxOf { it.name.substringBefore('-').toLong() })
    }

    @Test fun `a place that can't be written to hands the error on all the same`() {
        folder.writeText("not a folder")
        open()
        crash()
        assertEquals(1, handedOn.size)
    }

    @Test fun `switched off, nothing is written, and what waited goes`() {
        post.offline = true
        val reports = open()
        crash()
        reports.switched(false)
        assertFalse(folder.exists())
        crash()
        reports.fault("PostgrestError", "42501")
        assertEquals(2, handedOn.size)
        post.offline = false
        open()
        crash()
        assertEquals("nor when it opens again", emptyList<Any>(), post.sent)
        assertFalse(folder.exists())
    }

    @Test fun `until somebody new's switch is known, reports stay on the phone`() {
        val reports = open()
        reports.switched(null)
        reports.fault("PostgrestError", "42501")
        open()
        assertEquals(emptyList<Any>(), post.sent)
        assertEquals(1, files().size)
        open().switched(true)
        assertEquals(1, post.sent.size)
    }

    @Test fun `with somebody in, what waited goes only once the account has said it still may`() {
        store.edit().putString(UsageStats.WHO, "somebody").commit()
        open()
        crash()
        open()
        assertEquals("it may have been switched off on the website", emptyList<Any>(), post.sent)
        open().switched(true)
        assertEquals(1, post.sent.size)
        crash()
        open().switched(false)
        open()
        assertEquals(1, post.sent.size)
        assertFalse(folder.exists())
    }

    @Test fun `only a copy from a store reports as one`() {
        assertEquals("production", CrashReports.environment(debug = false, asked = "", source = "1798700000"))
        assertEquals("a release somebody built at home", null, CrashReports.environment(debug = false, asked = "", source = ""))
        assertEquals("test", CrashReports.environment(debug = false, asked = "test", source = ""))
        assertEquals(null, CrashReports.environment(debug = true, asked = "", source = "1798700000"))
        assertEquals("test", CrashReports.environment(debug = true, asked = "test", source = ""))
        assertEquals(null, CrashReports.environment(debug = true, asked = "production", source = ""))
    }

    @Test fun `off stays off when somebody new comes in, until theirs is known`() {
        val reports = open()
        reports.switched(false)
        reports.switched(null)
        crash()
        assertFalse(folder.exists())
        reports.switched(true)
        reports.fault("PostgrestError", "42501")
        assertEquals(1, post.sent.size)
    }

    @Test fun `a fault is sent once for each page, until the app is opened again`() {
        val reports = open()
        reports.on(Screen.Home, "phone")
        repeat(3) { reports.fault("PostgrestError", "42501") }
        reports.fault("PostgrestError", "42P01")
        reports.on(Screen.Stats, "phone")
        reports.fault("PostgrestError", "42501")
        assertEquals(3, post.sent.size)
        assertTrue("\"level\":\"error\"" in post.bodies.first())
        repeat(30) { reports.fault("PostgrestError", "$it") }
        assertEquals(20, post.sent.size)
    }

    @Test fun `faults without a connection don't pile up in the way of a crash`() {
        post.offline = true
        val reports = open()
        repeat(15) {
            now += java.time.Duration.ofSeconds(1)
            reports.fault("PostgrestError", "$it")
        }
        now += java.time.Duration.ofSeconds(1)
        crash()
        assertEquals(10, files().size)
        assertTrue(files().maxBy { it.name }.readText().contains("fatal"))
    }

    @Test fun `what ended the app without our code seeing it is told once`() {
        open().on(Screen.Book, "tablet")
        val left = noted
        ends += Ended(now.toEpochMilli() + 5, CrashReport.End.Native, 11, left)
        ends += Ended(now.toEpochMilli() - 5, CrashReport.End.NoAnswer, 0, left)
        open()
        val report = post.bodies.single()
        assertTrue(report, "Signal 11" in report && "\"screen\":\"Book\",\"layout\":\"tablet\"" in report)
        open()
        assertEquals(1, post.sent.size)
    }

    @Test fun `what ended it is only told from the first time this version opens`() {
        ends += Ended(now.toEpochMilli() - 5, CrashReport.End.NoAnswer, 0, "")
        open()
        assertEquals(emptyList<Any>(), post.sent)
    }

    @Test fun `a note this version can't read says no page`() {
        open()
        ends += Ended(now.toEpochMilli() + 5, CrashReport.End.NoAnswer, 0, "Beloved|a folder|x")
        open()
        val report = post.bodies.single()
        assertFalse(report, "Beloved" in report || "a folder" in report)
        assertTrue(report, "\"screen\":\"Other\",\"layout\":\"phone\"" in report)
    }

    @Test fun `a copy from a computer reports nothing and leaves the handler alone`() {
        val reports = open(environment = null)
        crash()
        reports.fault("PostgrestError", "42501")
        assertEquals(1, handedOn.size)
        assertFalse(folder.exists())
        assertEquals("", noted)
    }

    @Test fun `one on its way isn't sent twice`() {
        val answer = CompletableDeferred<Unit>()
        post.wait = answer
        val reports = open()
        reports.fault("PostgrestError", "1")
        reports.fault("PostgrestError", "2")
        answer.complete(Unit)
        assertEquals(2, post.sent.size)
        assertEquals(0, files().size)
    }
}
