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

/** A choice that's saved by itself, as soon as it's made. [what] says which one couldn't be. */
enum class Setting(val column: String, val what: String) {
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
    internal fun value(of: Setting): JsonPrimitive =
        if (of == Setting.FilterWords) JsonPrimitive(profile.filterProfanity) else row().getValue(of.column).jsonPrimitive

    internal fun with(setting: Setting, value: JsonPrimitive): Mine =
        if (setting == Setting.FilterWords) copy(profile = profile.copy(filterProfanity = value.boolean))
        else copy(settings = json.decodeFromJsonElement<AccountSettings>(JsonObject(row() + (setting.column to value))))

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
) : ViewModel() {
    /** What your account has, as far as the phone knows. */
    private var saved: Mine? = null

    /** What you chose last, until each is saved, in the order you did. */
    private val picked = linkedMapOf<Setting, JsonPrimitive>()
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

    private val told = MutableStateFlow<Pair<Setting, String>?>(null)

    /** The choice that couldn't be saved last, and why. Without a page that shows it, a note does. */
    val problem: StateFlow<Pair<Setting, String>?> = told.asStateFlow()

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
                    }
                } while (!current)
                couldnt.value = null
            } catch (e: BackendError) {
                couldnt.value = if (e.isOffline) Old.Offline else Old.Failed
            }
        }
    }

    fun set(setting: Setting, value: JsonPrimitive) {
        if (drawn.value?.value(setting) == value) return
        told.value = null
        // Behind those that wait already.
        picked -= setting
        picked[setting] = value
        changes++
        draw()
        if (setting == Setting.Stats) obey(value.boolean)
        if (saving?.isActive != true) saving = viewModelScope.launch { savePicks() }
    }

    /** One after the other. Those you went past meanwhile aren't sent. */
    private suspend fun savePicks() {
        while (true) {
            val (setting, value) = picked.entries.firstOrNull() ?: return
            var failed: BackendError? = null
            try {
                if (setting == Setting.FilterWords) backend.saveProfile(ProfileChanges(filterProfanity = value.boolean)) else backend.saveSetting(setting.column, value)
            } catch (e: BackendError) {
                // It may be saved all the same.
                if (!e.isUnsure || lastly()?.value(setting) != value) failed = e
            }
            val still = picked[setting] == value
            if (still) picked -= setting
            changes++
            if (failed == null) saved?.let { known(it.with(setting, value)) } else draw()
            if (failed != null && setting == Setting.Stats) drawn.value?.let { obey(it.settings.shareUsageStats) }
            if (failed != null && still) say(setting, "Couldn't save ${setting.what}. ${failed.again}")
        }
    }

    private fun say(setting: Setting, words: String) {
        if (told.subscriptionCount.value > 0) told.value = setting to words else notes.show(words)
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
        drawn.value = saved?.let { picked.entries.fold(it) { mine, (setting, value) -> mine.with(setting, value) } }
    }

    private companion object {
        const val COPY = "settings"
    }
}

/** What would help. */
internal val BackendError.again get() = if (isOffline) BookActions.OFFLINE else "Try again."
