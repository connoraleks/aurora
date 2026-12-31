package live.bookworms.app.usage

import android.content.SharedPreferences
import androidx.core.content.edit
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import live.bookworms.rules.Screen
import live.bookworms.rules.Signal
import live.bookworms.rules.Usage

/** Whoever does as the switch says too, and wants to know the page. */
interface Follows {
    /** Null: it isn't known, or not anymore. */
    fun switched(on: Boolean?)
    fun on(screen: Screen, layout: String)
}

/**
 * Anonymous usage stats (UsageStats.swift, src/lib/usage-stats.ts). [Signal] says what can be
 * counted. Nothing is while nobody is signed in, and nothing leaves the phone before the account has
 * said that it may (share_usage_stats): until then it waits, in memory only. For the main thread.
 */
class UsageStats(
    private val store: SharedPreferences,
    private val post: Post,
    private val scope: CoroutineScope,
    private val facts: Usage.Facts,
    private val looks: () -> Usage.Now,
    private val test: Boolean,
    /** What the account says, or null when it can't be asked. */
    private val ask: suspend () -> Boolean?,
    private val follows: Follows,
    private val now: () -> Instant = Instant::now,
    private val zone: () -> ZoneId = ZoneId::systemDefault,
    private val hash: (String) -> String = Usage::hash,
) : Counts {
    private val visit = UUID.randomUUID().toString()

    /** Who is in, and whether the account's switch is on, once that's known. */
    private var who: Usage.Who? = null
    private var on: Boolean? = null
    private val waiting = ArrayDeque<String>()
    private var asking: Job? = null
    private var askedAt: Instant? = null
    private var sending: Job? = null

    override var screen = Screen.Other
        private set

    /** Somebody is in. [since]: when they joined, which is only ever sent as "first week" and the like. */
    fun entered(userId: String, since: Instant?) {
        forget()
        val hashed = hash(userId)
        who = Usage.Who(hashed, visit, since)
        // Enough to know them by, and too little to be found by.
        val short = hashed.take(SHORT)
        if (store.getString(WHO, null) != short) {
            store.edit { putString(WHO, short) }
            follows.switched(null)
        }
        askAccount()
    }

    /**
     * The app is in front again. The switch may have been flipped elsewhere meanwhile, so nothing goes
     * until the account was heard. Settings is read then and says so ([switched]); this only asks when that didn't work.
     */
    fun reopened() {
        if (who == null || on != true) return
        on = null
        askedAt = now()
        follows.switched(null)
    }

    /** Nobody is, and the phone forgets who was. */
    fun left() {
        forget()
        store.edit { remove(WHO).remove(SEEN) }
    }

    /** The switch in Settings, as soon as it's flipped. */
    fun switched(on: Boolean) {
        if (who == null) return
        asking?.cancel()
        asking = null
        this.on = on
        follows.switched(on)
        if (on) return send()
        sending?.cancel()
        waiting.clear()
    }

    private fun forget() {
        asking?.cancel()
        sending?.cancel()
        asking = null
        askedAt = null
        waiting.clear()
        who = null
        on = null
    }

    private fun askAccount() {
        if (asking?.isActive == true || askedAt?.let { Duration.between(it, now()) < AGAIN } == true) return
        askedAt = now()
        asking = scope.launch { ask()?.let { switched(it) } }
    }

    override fun on(screen: Screen) {
        this.screen = screen
        follows.on(screen, looks().layout)
        val who = counted() ?: return
        val (isNew, seen) = Usage.countOnce(store.getString(SEEN, null), screen, now().atZone(zone()).toLocalDate().toString(), who.hash.take(SHORT))
        if (!isNew) return
        store.edit { putString(SEEN, seen) }
        count(Signal.viewed(screen))
    }

    override fun count(signal: Signal?) {
        val who = counted() ?: return
        waiting += Usage.message(signal ?: return, who, facts, looks(), test, now())
        while (waiting.size > MOST) waiting.removeFirst()
        send()
    }

    private fun counted() = who?.takeIf { on != false && it.hash !in Usage.EXCLUDED }

    private fun send() {
        if (on == null) return askAccount()
        if (sending?.isActive == true) return
        sending = scope.launch {
            while (on == true && waiting.isNotEmpty()) {
                val these = waiting.toList()
                if (!post.send(Usage.URL, "application/json", Usage.batch(these))) return@launch
                waiting.removeAll { one -> these.any { it === one } }
            }
        }
    }

    companion object {
        /** Who is in, also before the account answered. [CrashReports] looks whether anybody is. */
        internal const val WHO = "who"
        private const val SEEN = "screens"
        private const val MOST = 20
        private const val SHORT = 12
        private val AGAIN: Duration = Duration.ofSeconds(30)
    }
}
