package live.bookworms.app.usage

import android.content.SharedPreferences
import androidx.core.content.edit
import java.io.File
import java.time.Instant
import java.util.UUID
import kotlin.coroutines.CoroutineContext
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject
import live.bookworms.rules.CrashReport
import live.bookworms.rules.Screen
import live.bookworms.rules.Usage

/** How the app ended an earlier time, by what Android remembers. [note] is what the app left it: see [CrashReports.on]. */
data class Ended(val at: Long, val how: CrashReport.End, val signal: Int, val note: String)

/**
 * Says when the app broke (CrashReports.swift). [CrashReport] decides what's in a report. It's
 * written to [folder] as it happens and sent from there, a crash the next time the app opens. The
 * switch of the usage stats stops this too, and what was still here then goes unsent.
 */
class CrashReports(
    private val folder: File,
    private val store: SharedPreferences,
    private val post: Post,
    private val scope: CoroutineScope,
    private val facts: Usage.Facts,
    private val arch: String,
    /** "production", or "test" for a copy made to try this. Null reports nothing. */
    private val environment: String?,
    /** How the app ended before. */
    private val ends: () -> List<Ended>,
    /** Leaves Android a note for the next of [ends]. */
    private val note: (String) -> Unit,
    private val now: () -> Instant = Instant::now,
    private val turns: CoroutineContext = Dispatchers.IO,
) : Follows {
    private enum class Switch { On, Off, Waiting }

    // With somebody in, on is only on once their account has said so again: it can be switched off elsewhere.
    @Volatile private var switch = (Switch.entries.find { it.name == store.getString(SWITCH, null) } ?: Switch.On)
        .let { if (it == Switch.On && store.contains(UsageStats.WHO)) Switch.Waiting else it }
    @Volatile private var place = Screen.Other to LAYOUTS.first()
    private val told = mutableSetOf<String>()
    private var sending: Job? = null
    private var more = false

    /** First thing when the app opens, before anything that could break. */
    fun start() {
        if (environment == null) return
        val before = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                if (switch != Switch.Off) write(CrashReport.of(error, about()))
            } catch (_: Throwable) {
            }
            // Android's own, which ends the app and says so.
            before?.uncaughtException(thread, error)
        }
        scope.launch {
            withContext(turns) { tellEnds() }
            send()
        }
    }

    override fun on(screen: Screen, layout: String) {
        place = screen to layout
        if (environment != null) note(listOf(screen.word, layout, facts.version, facts.build).joinToString("|"))
    }

    override fun switched(on: Boolean?) {
        val next = when (on) {
            true -> Switch.On
            false -> Switch.Off
            // Off stays off until their own is known.
            null -> if (switch == Switch.Off) Switch.Off else Switch.Waiting
        }
        switch = next
        store.edit { putString(SWITCH, next.name) }
        if (environment == null) return
        if (next != Switch.Off) return send()
        sending?.cancel()
        // In turn with what is being written, or that would stay.
        scope.launch(turns) { synchronized(this@CrashReports) { if (switch == Switch.Off) folder.deleteRecursively() } }
    }

    /** Something the app went on from. Once for each page until the app is opened again. For any thread. */
    fun fault(type: String, code: String) {
        if (environment == null || switch == Switch.Off) return
        val about = about()
        if (!synchronized(told) { told.size < FAULTS && told.add("$type|$code|${about.screen}") }) return
        scope.launch {
            withContext(turns) { write(CrashReport.fault(type, code, about)) }
            send()
        }
    }

    private fun about(place: Pair<Screen, String> = this.place, facts: Usage.Facts = this.facts, at: Instant = now()) =
        CrashReport.About(place.first, place.second, facts, arch, environment.orEmpty(), at)

    /** A phone that's full, or anything else here, may not get in the way of the app. */
    private fun write(report: JsonObject) = synchronized(this) {
        // Also when it was switched off while this waited for its turn.
        if (switch != Switch.Off) try {
            folder.mkdirs()
            files().dropLast(MOST - 1).forEach(File::delete)
            File(folder, "%013d-%s.json".format(now().toEpochMilli(), UUID.randomUUID())).writeText(report.toString())
        } catch (_: Throwable) {
        }
    }

    /** The oldest first. */
    private fun files() = folder.listFiles().orEmpty().sortedBy { it.name }

    private fun tellEnds() {
        val last = store.getLong(LAST_END, -1)
        val all = if (last < 0) emptyList() else ends().filter { it.at > last }
        store.edit { putLong(LAST_END, all.maxOfOrNull { it.at } ?: if (last < 0) now().toEpochMilli() else last) }
        for (end in all) write(CrashReport.ended(end.how, end.signal, left(end)))
    }

    /** Where it was then, and in which version. */
    private fun left(end: Ended): CrashReport.About {
        val parts = end.note.split("|")
        val screen = Screen.entries.find { it.word == parts[0] }
        val at = Instant.ofEpochMilli(end.at)
        if (screen == null || parts.size != 4 || parts[1] !in LAYOUTS || parts.drop(2).any { !VERSION.matches(it) }) return about(Screen.Other to LAYOUTS.first(), at = at)
        return about(screen to parts[1], facts.copy(version = parts[2], build = parts[3]), at)
    }

    private fun send() {
        if (environment == null || switch != Switch.On) return
        more = true
        if (sending?.isActive == true) return
        sending = scope.launch {
            while (more) {
                more = false
                for (file in withContext(turns) { files() }) {
                    val sent = withContext(turns) { runCatching { CrashReport.envelope(file.readText(), DSN, now()) }.getOrNull() }
                    if (sent != null && !post.send(sent.first, "application/x-sentry-envelope", sent.second)) return@launch
                    withContext(turns) { file.delete() }
                    if (switch != Switch.On) return@launch
                }
            }
        }
    }

    companion object {
        /** Where reports go. Not a secret: it can only add reports, never read them. */
        const val DSN = "https://6a52852eaf2157a8e2244a9adc2a76bf@o4512658282381312.ingest.us.sentry.io/4512694727933952"

        /** What a copy's reports are called. Null for one that sends none: any that was built on a computer, unless it was [asked] to try them. */
        fun environment(debug: Boolean, asked: String, source: String): String? = if (asked == "test") asked else "production".takeIf { !debug && source.toLongOrNull() != null }

        val LAYOUTS = listOf("phone", "unfolded", "tablet")
        private val VERSION = Regex("""[\w.-]{1,40}""")
        private const val SWITCH = "reports"
        private const val LAST_END = "last-end"
        private const val FAULTS = 20
        private const val MOST = 10
    }
}
