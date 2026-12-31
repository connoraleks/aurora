package live.bookworms.rules

import java.net.URI
import java.time.Instant
import java.util.UUID
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject

/**
 * What the app says when it broke (src/domain/error-reports.ts, CrashReports.swift). A report is
 * made here from these parts and no others, so there's nothing to take out of it afterwards. What an
 * error says can quote a title or a name, so it's swapped for a sentence from a list, or left out.
 *
 * Another part means changing the privacy policy and Google Play's data answers first.
 */
object CrashReport {
    /** Where and on what it happened. [environment] is "production", or "test" for a build made to try this out. */
    data class About(val screen: Screen, val layout: String, val facts: Usage.Facts, val arch: String, val environment: String, val at: Instant)

    /** How the app ended when no code of ours saw it. */
    enum class End(val type: String, val sentence: String?) {
        Native("NativeCrash", null),
        NoAnswer("NoAnswer", "The app stopped answering"),
        Memory("OutOfMemory", "The phone closed the app, maybe for using too much memory"),
    }

    private const val ID = "live.bookworms.app"
    private const val OURS = "live.bookworms."
    private const val HANDLED = "handled-error"
    private const val CAUSES = 5
    private const val FRAMES = 100

    /** An error nothing caught, and what caused it. */
    fun of(error: Throwable, about: About): JsonObject {
        val chain = generateSequence(error) { it.cause }.take(CAUSES).fold(emptyList<Throwable>()) { all, one -> if (all.any { it === one }) all else all + one }
        return report("fatal", about) {
            // Sentry wants the first cause first, and the oldest call.
            for (one in chain.reversed()) addJsonObject {
                val name = one.javaClass.name
                put("type", plain(name.substringAfterLast('.')) ?: "Error")
                put("value", one.message?.let { knownMessage(it) ?: "(message left out)" } ?: "(no message)")
                plain(name.substringBeforeLast('.', ""))?.let { put("module", it) }
                mechanism("uncaught", handled = false)
                putJsonObject("stacktrace") { putJsonArray("frames") { one.stackTrace.take(FRAMES).reversed().forEach { addJsonObject { frame(it) } } } }
            }
        }
    }

    /** Something that went wrong and that the app went on from: its [type] and [code]. */
    fun fault(type: String, code: String, about: About): JsonObject {
        val kind = plain(type) ?: "Error"
        val word = plain(code) ?: "none"
        val report = report("error", about, "code" to word) {
            addJsonObject {
                put("type", kind)
                put("value", word)
                mechanism(HANDLED, handled = true)
            }
        }
        // One issue for each fault and screen, wherever it was caught.
        return JsonObject(report + ("fingerprint" to buildJsonArray { listOf(kind, word, about.screen.word).forEach(::add) }))
    }

    fun ended(how: End, signal: Int, about: About): JsonObject = report("fatal", about) {
        addJsonObject {
            put("type", how.type)
            put("value", how.sentence ?: "Signal $signal")
            mechanism("exit", handled = false)
        }
    }

    private fun report(level: String, about: About, vararg tags: Pair<String, String>, errors: kotlinx.serialization.json.JsonArrayBuilder.() -> Unit) = buildJsonObject {
        put("event_id", UUID.randomUUID().toString().replace("-", ""))
        put("timestamp", about.at.toEpochMilli() / 1000.0)
        put("platform", "java")
        put("level", level)
        put("environment", about.environment)
        put("release", "$ID@${about.facts.version}+${about.facts.build}")
        put("dist", about.facts.build)
        put("transaction", about.screen.word)
        putJsonObject("tags") {
            put("screen", about.screen.word)
            put("layout", about.layout)
            tags.forEach { (name, value) -> put(name, value) }
        }
        putJsonObject("exception") { putJsonArray("values", errors) }
        putJsonObject("contexts") {
            putJsonObject("device") {
                put("family", "Android")
                put("model", about.facts.model)
                put("arch", about.arch)
            }
            putJsonObject("os") {
                put("name", "Android")
                put("version", about.facts.system)
            }
            putJsonObject("app") {
                put("app_identifier", ID)
                put("app_version", about.facts.version)
                put("app_build", about.facts.build)
            }
        }
        // An empty place, sent as one: without it Sentry looks up the city of the connection.
        putJsonObject("user") { putJsonObject("geo") {} }
        putJsonObject("sdk") {
            put("name", "bookworms.android")
            put("version", "1.0.0")
            putJsonObject("settings") { put("infer_ip", "never") }
        }
    }

    private fun JsonObjectBuilder.mechanism(type: String, handled: Boolean) = putJsonObject("mechanism") {
        put("type", type)
        put("handled", handled)
    }

    private fun JsonObjectBuilder.frame(call: StackTraceElement) {
        plain(call.methodName)?.let { put("function", it) }
        plain(call.className)?.let { put("module", it) }
        plain(call.fileName)?.let { put("filename", it) }
        if (call.lineNumber >= 0) put("lineno", call.lineNumber)
        put("in_app", call.className.startsWith(OURS))
    }

    /** A name as written in code, or null. A space or a quote means it isn't one. */
    private fun plain(name: String?): String? = name?.takeIf { it.length <= 200 && Regex("""[\w.$<>-]+""").matches(it) }

    /** What Android, Kotlin and Compose say when something breaks, and what's sent in its place. The first that fits. */
    private val KNOWN = listOf(
        "null object reference|NullPointerException" to "Found nothing where a value was needed",
        "out of bounds|out of range|^length=\\d+; index=" to "Index out of range",
        "^Key .* was already used" to "Two entries with the same key",
        "^Failed to allocate|OutOfMemory" to "Ran out of memory",
        "^stack size " to "Ran out of stack",
        "divide by zero" to "Divided by zero",
        "has not been initialized" to "Used something before it was made",
        "Only the original thread|main thread|wrong thread" to "Ran on the wrong thread",
        "infinity maximum height|infinity maximum width|infinite (?:height|width)" to "A list was given no end",
        "^Can't represent a (?:size|width|height)" to "Something was too large to lay out",
        "is empty\\.?$|no element|NoSuchElement" to "Looked for something in an empty list",
        "cannot be cast to" to "Found another kind of thing than it expected",
        "recycled bitmap" to "Drew a picture that was gone",
        "data parcel size" to "Kept too much for when the app is closed",
        "No Activity found" to "No app could open that",
        "was not provided|CompositionLocal .* not present" to "A screen is missing something it reads",
    ).map { (pattern, sentence) -> Regex(pattern) to sentence }

    fun knownMessage(words: String): String? = KNOWN.firstOrNull { (pattern) -> pattern.containsMatchIn(words) }?.second

    /** The request that delivers a [report]: where to, and what. Null when the report was cut off. */
    fun envelope(report: String, dsn: String, now: Instant): Pair<String, String>? {
        val whole = runCatching { Json.parseToJsonElement(report) as? JsonObject }.getOrNull() ?: return null
        val id = (whole["event_id"] as? JsonPrimitive)?.contentOrNull ?: return null
        val to = URI(dsn)
        val head = buildJsonObject {
            put("event_id", id)
            put("sent_at", now.toString())
        }
        return "https://${to.host}/api${to.path}/envelope/?sentry_version=7&sentry_key=${to.userInfo}&sentry_client=bookworms.android%2F1.0.0" to "$head\n{\"type\":\"event\"}\n$whole"
    }
}
