package live.bookworms.rules

import java.time.Instant
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CrashReportTest {
    private val about = CrashReport.About(Screen.Library, "phone", Usage.Facts("1.2", "7", "Google Pixel 9", "16"), "arm64-v8a", "production", Instant.parse("2026-12-31T12:00:00Z"))
    private fun of(error: Throwable) = CrashReport.of(error, about)

    private fun errors(report: JsonObject) = report.getValue("exception").jsonObject.getValue("values").jsonArray.map { it.jsonObject }
    private fun JsonObject.word(name: String) = getValue(name).jsonPrimitive.content
    private fun frames(error: JsonObject) = error.getValue("stacktrace").jsonObject.getValue("frames").jsonArray.map { it.jsonObject }

    /** Every name in it, however deep. */
    private fun names(part: JsonElement): Set<String> = when (part) {
        is JsonObject -> part.keys + part.values.flatMap(::names)
        is JsonArray -> part.flatMap(::names).toSet()
        else -> emptySet()
    }

    @Test fun `what an error says stays behind unless it's one of the usual`() {
        val said = mapOf(
            "Couldn't open \"Beloved\"" to "(message left out)",
            null to "(no message)",
            "Index 5 out of bounds for length 5" to "Index out of range",
            "length=3; index=3" to "Index out of range",
            "Attempt to invoke virtual method 'int java.lang.String.length()' on a null object reference" to "Found nothing where a value was needed",
            "Key \"Beloved\" was already used. If you are using LazyColumn/Row please make sure you provide a unique key for each item." to "Two entries with the same key",
            "Failed to allocate a 1048592 byte allocation with 24 free bytes" to "Ran out of memory",
            "stack size 8192KB" to "Ran out of stack",
            "divide by zero" to "Divided by zero",
            "lateinit property beloved has not been initialized" to "Used something before it was made",
            "Only the original thread that created a view hierarchy can touch its views." to "Ran on the wrong thread",
        )
        for ((words, sent) in said) assertEquals(sent, errors(of(IllegalStateException(words))).single().word("value"))
    }

    @Test fun `nothing somebody typed is anywhere in it`() {
        val error = IllegalStateException("Couldn't open Beloved", RuntimeException("Beloved, by Toni"))
        error.addSuppressed(RuntimeException("Beloved"))
        error.stackTrace = arrayOf(StackTraceElement("live.bookworms.app.Beloved one", "read Beloved", "Beloved by Toni", 3), StackTraceElement("live.bookworms.app.Reads", "open", "Reads.kt", 7))
        val report = of(error)
        assertFalse(report.toString(), "Beloved" in report.toString())
        assertEquals("open", frames(errors(report).last()).last { "function" in it }.word("function"))
    }

    @Test fun `has these parts and no others`() = assertEquals(
        setOf(
            "event_id", "timestamp", "platform", "level", "environment", "release", "dist", "transaction", "tags", "exception", "contexts", "user", "sdk", "screen", "layout", "values", "type", "value", "module", "mechanism", "handled",
            "stacktrace", "frames", "function", "filename", "lineno", "in_app", "device", "os", "app", "family", "model", "arch", "name", "version", "app_identifier", "app_version", "app_build", "geo", "settings", "infer_ip",
        ),
        names(of(IllegalStateException("x"))),
    )

    @Test fun `says which app, which phone and which screen, and nobody`() {
        val report = of(IllegalStateException())
        assertEquals("live.bookworms.app@1.2+7", report.word("release"))
        assertEquals(listOf("java", "fatal", "production", "Library"), listOf("platform", "level", "environment", "transaction").map { report.word(it) })
        assertEquals("""{"screen":"Library","layout":"phone"}""", report.getValue("tags").toString())
        assertEquals("""{"geo":{}}""", report.getValue("user").toString())
        assertEquals("Google Pixel 9", report.getValue("contexts").jsonObject.getValue("device").jsonObject.word("model"))
        assertTrue(Regex("[0-9a-f]{32}").matches(report.word("event_id")))
    }

    @Test fun `what caused it comes too, the first cause first`() {
        val report = of(IllegalStateException("a", IllegalArgumentException("b", RuntimeException("c"))))
        assertEquals(listOf("RuntimeException", "IllegalArgumentException", "IllegalStateException"), errors(report).map { it.word("type") })
        assertEquals("java.lang", errors(report).first().word("module"))
    }

    @Test fun `causes that go round, and very many, end`() {
        val first = RuntimeException()
        first.initCause(RuntimeException(first))
        assertEquals(2, errors(of(first)).size)
        assertEquals(5, errors(of((1..20).fold(RuntimeException()) { cause, _ -> RuntimeException(cause) })).size)
    }

    @Test fun `the calls are the newest last, and only ours are ours`() {
        val error = IllegalStateException()
        error.stackTrace = Array(300) { StackTraceElement(if (it == 0) "live.bookworms.app.Home" else "androidx.compose.Runtime", "call$it", "File.kt", it) }
        val frames = frames(errors(of(error)).single())
        assertEquals(100, frames.size)
        assertEquals(listOf("call0", "live.bookworms.app.Home", "File.kt", "0", "true"), listOf("function", "module", "filename", "lineno", "in_app").map { frames.last().word(it) })
        assertEquals("false", frames.first().word("in_app"))
    }

    @Test fun `a fault the app went on from is its kind and code`() {
        val report = CrashReport.fault("PostgrestError", "42501", about)
        assertEquals("error", report.word("level"))
        assertEquals("""{"screen":"Library","layout":"phone","code":"42501"}""", report.getValue("tags").toString())
        assertEquals("""["PostgrestError","42501","Library"]""", report.getValue("fingerprint").toString())
        val error = errors(report).single()
        assertEquals("""{"type":"PostgrestError","value":"42501","mechanism":{"type":"handled-error","handled":true}}""", error.toString())
        assertEquals("none", errors(CrashReport.fault("PostgrestError", "no such book: Beloved", about)).single().word("value"))
    }

    @Test fun `what ended the app when no code of ours saw it`() {
        assertEquals("""{"type":"NativeCrash","value":"Signal 11","mechanism":{"type":"exit","handled":false}}""", errors(CrashReport.ended(CrashReport.End.Native, 11, about)).single().toString())
        assertEquals(listOf("The app stopped answering", "The phone closed the app, maybe for using too much memory"), listOf(CrashReport.End.NoAnswer, CrashReport.End.Memory).map { errors(CrashReport.ended(it, 0, about)).single().word("value") })
    }

    @Test fun `travels as Sentry reads it`() {
        val report = of(IllegalStateException())
        val (url, body) = CrashReport.envelope(report.toString(), "https://key@o1.ingest.us.sentry.io/42", Instant.parse("2026-12-31T13:00:00Z"))!!
        assertEquals("https://o1.ingest.us.sentry.io/api/42/envelope/?sentry_version=7&sentry_key=key&sentry_client=bookworms.android%2F1.0.0", url)
        val lines = body.lines()
        assertEquals("""{"event_id":"${report.word("event_id")}","sent_at":"2026-12-31T13:00:00Z"}""", lines[0])
        assertEquals("""{"type":"event"}""", lines[1])
        assertEquals(report, Json.parseToJsonElement(lines[2]))
        assertEquals(3, lines.size)
    }

    @Test fun `half a report isn't sent`() {
        for (half in listOf("", "{\"event_id\":\"ab", "[]", "{}")) assertNull(half, CrashReport.envelope(half, "https://key@o1.ingest.us.sentry.io/42", Instant.EPOCH))
    }
}
