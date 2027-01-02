package live.bookworms.app.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import live.bookworms.app.data.AccountBackend
import live.bookworms.app.data.AccountSettings
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Profile
import live.bookworms.app.data.ProfileChanges
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.rules.NotifyCategory
import live.bookworms.rules.NotifyChannel
import live.bookworms.rules.NotifyPrefs

/** Something you choose in Settings, saved by itself as soon as you do. [what] says which one couldn't be. */
sealed interface Pick {
    val what: String
}

/** Whether [news] comes by [channel]. */
data class NewsPick(val news: NotifyCategory, val channel: NotifyChannel) : Pick {
    override val what get() = "the ${channel.name} switch for ${news.label}"
}

/** A choice with a [column] of its own. */
enum class Setting(val column: String, override val what: String) : Pick {
    Icons("icon_size", "the icon size"),
    Format("default_format", "what you usually read"),
    Progress("progress_unit", "how you log progress"),
    Shield("default_spoiler_shield", "the spoiler shield"),
    FilterWords("filter_profanity", "Filter strong language"),
    WhoSees("shelf_visibility", "who can see your reading"),
    PublicPage("public_page", "who can open your page"),
    Requests("friend_requests_from", "who can send you requests"),
    Messages("messages_from", "who can message you"),
    Reading("show_reading_now", "Show when I'm reading"),
    Picks("weekly_picks", "Picked for you"),
    Stats("share_usage_stats", "your choice about usage stats"),
}

/** What Settings is about: what you say about yourself, and what you chose. */
@Serializable
data class Mine(val profile: Profile, val settings: AccountSettings) {
    internal fun value(of: Pick): JsonPrimitive = when (of) {
        is NewsPick -> JsonPrimitive(NotifyPrefs(settings.notify)[of.news, of.channel])
        Setting.FilterWords -> JsonPrimitive(profile.filterProfanity)
        is Setting -> row().getValue(of.column).jsonPrimitive
    }

    internal fun with(pick: Pick, value: JsonPrimitive): Mine = when (pick) {
        is NewsPick -> copy(settings = settings.copy(notify = NotifyPrefs(settings.notify).with(pick.news, pick.channel, value.boolean)))
        Setting.FilterWords -> copy(profile = profile.copy(filterProfanity = value.boolean))
        is Setting -> copy(settings = json.decodeFromJsonElement<AccountSettings>(JsonObject(row() + (pick.column to value))))
    }

    private fun row() = json.encodeToJsonElement(settings).jsonObject
}

private val json = Json { encodeDefaults = true }

/**
 * Your settings. They're on your account, so the iPhone and the website have the same, and kept on
 * the phone so the app opens as you have it. A choice shows as soon as you make it and goes back
 * when it can't be saved. Each is sent alone: what you chose elsewhere since stays as it is.
 */
class SettingsModel(
    private val backend: AccountBackend, private val copies: SavedCopies, private val userId: String, private val notes: Notes,
    /** Whether usage stats and crash reports may be sent: what the account says, and what you pick, as soon as it's known. */
    private val obey: (stats: Boolean) -> Unit = {},
    /** The time zone the phone is in, for emails that say when a meeting is. */
    private val zone: () -> String? = { null },
) : ViewModel() {
    /** What your account has, as far as the phone knows. */
    private var saved: Mine? = null

    /** What you chose last, until each is saved, in the order you did. */
    private val picked = linkedMapOf<Pick, JsonPrimitive>()
    private var saving: Job? = null
    private var asking: Job? = null

    /** Goes up with every change, so an answer from before one is known to be old. */
    private var changes = 0

    private val drawn = MutableStateFlow<Mine?>(null)

    /** Null until they're known. */
    val now: StateFlow<Mine?> = drawn.asStateFlow()

    private val couldnt = MutableStateFlow<Old?>(null)

    /** They couldn't be loaded, and what's shown may be old. */
    val trouble: StateFlow<Old?> = couldnt.asStateFlow()

    private val told = MutableStateFlow<Pair<Pick, String>?>(null)

    /** The choice that couldn't be saved last, and why. Without a page that shows it, a note does. */
    val problem: StateFlow<Pair<Pick, String>?> = told.asStateFlow()

    private val reading = viewModelScope.launch {
        val last = copies.read(userId, COPY, Mine.serializer()) ?: return@launch
        if (saved == null) keep(last)
    }

    /** What can't be asked stays as it was. When you changed something meanwhile, it asks again once that's saved. */
    fun load() {
        if (asking?.isActive == true) return
        asking = viewModelScope.launch {
            reading.join()
            try {
                do {
                    saving?.join()
                    val before = changes
                    val fresh = ask()
                    val current = changes == before
                    if (current) {
                        obey(fresh.settings.shareUsageStats)
                        known(fresh)
                        moved(fresh.settings.timeZone)
                    }
                } while (!current)
                couldnt.value = null
            } catch (e: BackendError) {
                couldnt.value = if (e.isOffline) Old.Offline else Old.Failed
            }
        }
    }

    /** The account still has you at [last]. When that can't be changed, the next time it's asked does. */
    private fun moved(last: String?) {
        val here = zone()?.takeIf { it != last } ?: return
        viewModelScope.launch {
            try {
                backend.saveTimeZone(here)
            } catch (_: BackendError) {
            }
        }
    }

    fun set(pick: Pick, value: JsonPrimitive) {
        if (drawn.value?.value(pick) == value) return
        told.value = null
        // Behind those that wait already.
        picked -= pick
        picked[pick] = value
        changes++
        draw()
        if (pick == Setting.Stats) obey(value.boolean)
        if (saving?.isActive != true) saving = viewModelScope.launch { savePicks() }
    }

    /** One after the other. Those you went past meanwhile aren't sent. */
    private suspend fun savePicks() {
        while (true) {
            val (pick, value) = picked.entries.firstOrNull() ?: return
            var failed: BackendError? = null
            try {
                when (pick) {
                    is NewsPick -> backend.saveNotify(pick.news, pick.channel, value.boolean)
                    Setting.FilterWords -> backend.saveProfile(ProfileChanges(filterProfanity = value.boolean))
                    is Setting -> backend.saveSetting(pick.column, value)
                }
            } catch (e: BackendError) {
                // It may be saved all the same.
                if (!e.isUnsure || lastly()?.value(pick) != value) failed = e
            }
            val still = picked[pick] == value
            if (still) picked -= pick
            changes++
            if (failed == null) saved?.let { known(it.with(pick, value)) } else draw()
            if (failed != null && pick == Setting.Stats) drawn.value?.let { obey(it.settings.shareUsageStats) }
            if (failed != null && still) say(pick, "Couldn't save ${pick.what}. ${failed.again}")
        }
    }

    private fun say(pick: Pick, words: String) {
        if (told.subscriptionCount.value > 0) told.value = pick to words else notes.show(words)
    }

    /** You left the page, and have seen it. */
    fun left() {
        told.value = null
    }

    /** What you say about yourself was saved. */
    fun saw(change: ProfileChanges) {
        val had = saved ?: return
        changes++
        viewModelScope.launch { known(had.copy(profile = change.on(had.profile))) }
    }

    /** Your picture is another one, or none. */
    fun pictured(url: String?) {
        val had = saved ?: return
        changes++
        viewModelScope.launch { known(had.copy(profile = had.profile.copy(avatarUrl = url))) }
    }

    private suspend fun ask() = Mine(backend.profile(), backend.settings() ?: AccountSettings())

    /** Null when it can't be asked. */
    private suspend fun lastly(): Mine? = try {
        ask()
    } catch (_: BackendError) {
        null
    }

    private suspend fun known(mine: Mine) {
        keep(mine)
        copies.write(userId, COPY, Mine.serializer(), mine)
    }

    private fun keep(mine: Mine) {
        saved = mine
        draw()
    }

    private fun draw() {
        drawn.value = saved?.let { picked.entries.fold(it) { mine, (pick, value) -> mine.with(pick, value) } }
    }

    private companion object {
        const val COPY = "settings"
    }
}

/** What would help. */
internal val BackendError.again get() = if (isOffline) BookActions.OFFLINE else "Try again."
