package live.bookworms.app.data

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.rules.NotifyCategory
import live.bookworms.rules.NotifyChannel

/** What you say about yourself. [filterProfanity] covers swear words in what others write. */
@Serializable
data class Profile(
    val username: String,
    @SerialName("display_name") val displayName: String,
    val bio: String? = null,
    @SerialName("avatar_url") val avatarUrl: String? = null,
    @SerialName("favorite_genres") val genres: List<String> = emptyList(),
    @SerialName("filter_profanity") val filterProfanity: Boolean = true,
)

/** What to change on your profile. The rest stays as it is. An empty [bio] takes it away. */
data class ProfileChanges(
    val username: String? = null,
    val displayName: String? = null,
    val bio: String? = null,
    val genres: List<String>? = null,
    val filterProfanity: Boolean? = null,
) {
    /** What [profile] is once they're saved. */
    fun on(profile: Profile) = profile.copy(
        username = username ?: profile.username,
        displayName = displayName ?: profile.displayName,
        bio = if (bio != null) bio.ifEmpty { null } else profile.bio,
        genres = genres ?: profile.genres,
        filterProfanity = filterProfanity ?: profile.filterProfanity,
    )
}

/** The choices on your account that this app has a use for. Somebody who never chose has these (src/domain/settings.ts). */
@Serializable
data class AccountSettings(
    @SerialName("icon_size") val iconSize: String = "standard",
    @SerialName("default_format") val defaultFormat: String? = null,
    @SerialName("progress_unit") val progressUnit: String = "page",
    @SerialName("default_spoiler_shield") val spoilerShield: Boolean = true,
    @SerialName("shelf_visibility") val shelfVisibility: String = "friends_and_clubs",
    @SerialName("friend_requests_from") val friendRequestsFrom: String = "everyone",
    @SerialName("messages_from") val messagesFrom: String = "friends",
    @SerialName("show_reading_now") val showReadingNow: Boolean = true,
    /** Usage stats and crash reports, from the website and the apps. */
    @SerialName("share_usage_stats") val shareUsageStats: Boolean = true,
    @SerialName("weekly_picks") val weeklyPicks: Boolean = true,
    /** Whether somebody without an account can open your page from its link. */
    @SerialName("public_page") val publicPage: Boolean = false,
    /** What you switched on and off of your news, for [live.bookworms.rules.NotifyPrefs]. */
    val notify: JsonElement = JsonObject(emptyMap()),
    /** Where you were last, in the website or an app. */
    @SerialName("time_zone") val timeZone: String? = null,
)

/** A note to the people who make the app. */
data class Feedback(val words: String, val screen: String, val version: String, val device: String)

/** What decides if Home asks you to bring somebody: whether you logged any reading yet, and put that card away, on any device. */
@Serializable
data class Invitation(@SerialName("has_logged") val hasLogged: Boolean, val done: Boolean)

/** Everything Settings asks and saves, by the rules of [BookBackend]. */
interface AccountBackend {
    suspend fun profile(): Profile

    /** Throws [UsernameTaken] when somebody else has it. */
    suspend fun saveProfile(changes: ProfileChanges)

    /** Null when you never chose any. */
    suspend fun settings(): AccountSettings?

    /** Only [column], so a choice made on another phone stays. */
    suspend fun saveSetting(column: String, value: JsonPrimitive)

    /** Whether [category] of news comes by [channel], and nothing else about your news. */
    suspend fun saveNotify(category: NotifyCategory, channel: NotifyChannel, on: Boolean)

    /** Where you are: [zone] is what the phone calls it, such as "America/New_York". */
    suspend fun saveTimeZone(zone: String)

    /** Everything Book Worms has about you, as a JSON file. */
    suspend fun myData(): ByteArray

    suspend fun sendFeedback(feedback: Feedback)

    /** Apple keeps a list of the apps you signed in to, and only you can take one off it. */
    suspend fun joinedWithApple(): Boolean

    suspend fun invitation(): Invitation

    /** Puts Home's card for it away, for good. */
    suspend fun closeInvitation()

    /** Whether Make it yours was open once, on any phone or the website. */
    suspend fun hadMakeItYours(): Boolean
    suspend fun sawMakeItYours()

    /** How many reports wait, or null for everyone who doesn't run Book Worms. */
    suspend fun openReports(): Int?

    /** For good: your pictures, then everything else. */
    suspend fun deleteAccount()
}
