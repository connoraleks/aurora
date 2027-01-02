package live.bookworms.rules

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

/** The groups of news you switch on and off (src/domain/notifications.ts). [emailed]: it can come by email. Messages never do. */
enum class NotifyCategory(val key: String, val label: String, val hint: String, internal val push: Boolean = true, internal val email: Boolean = false, val emailed: Boolean = true) {
    Messages("messages", "Messages", "From friends, and the first new one in a club's chat. Mute any chat from its menu.", emailed = false),
    Replies("replies", "Replies to you", "When someone answers your comment, your review or a shelf you shared.", email = true),
    Discussion("discussion", "Club discussions", "New posts you can read without spoilers. Several posts fold into one."),
    Meetings("meetings", "Meetings", "New, moved and canceled meetings, and a reminder the day before.", email = true),
    Clubs("clubs", "Club news", "Votes, polls, the next club read, finished quests, club goals, being made a club's owner, and new members (for admins)."),
    Friends("friends", "Friends and invites", "Friend requests, duels, club invites, guestbook notes, books and notes friends send you, buddy reads, books you lend and borrow, books friends suggest for your shelves, and when someone accepts your request.", email = true),
    Cheers("cheers", "Cheers", "When friends cheer your reading.", push = false),
    Reviews("reviews", "Friends' reviews", "When a friend writes a review. Off, their reviews still show in Friends, under Activity.", push = false),
    Goals("goals", "Your goals", "When you fall behind on a book you want to finish by a date.");

    companion object {
        private val FRIENDS = setOf("friend_request", "friend_accepted", "club_invite", "guestbook", "recommendation", "recommendation_added", "shelf_suggestion", "shelf_suggestion_added", "shelf_copied")
        private val FRIENDLY = listOf("duel_", "spot_note", "buddy_", "loan_", "file_")

        /** What a [kind] of news belongs to. One this version doesn't know is the clubs'. */
        fun of(kind: String): NotifyCategory = when {
            Notification.isMessage(kind) -> Messages
            kind == "reply" || kind == "review_reply" || kind == "shelf_reply" -> Replies
            kind == "friend_review" -> Reviews
            kind == "discussion" -> Discussion
            kind.startsWith("meeting_") -> Meetings
            kind in FRIENDS || FRIENDLY.any(kind::startsWith) -> Friends
            kind == "cheer" -> Cheers
            kind == "finish_behind" -> Goals
            else -> Clubs
        }
    }
}

/** How news reaches you outside the app. */
enum class NotifyChannel(val key: String) { Push("push"), Email("email") }

/** What's switched on: what's [stored], of whatever shape, over what everybody starts with. */
class NotifyPrefs(private val stored: JsonElement?) {
    operator fun get(category: NotifyCategory, channel: NotifyChannel): Boolean =
        stored.parts?.get(category.key).parts?.get(channel.key).let { it as? JsonPrimitive }?.takeIf { !it.isString }?.booleanOrNull
            ?: if (channel == NotifyChannel.Push) category.push else category.email

    /** What to store for one switch: everything else stays as it was, also what this version doesn't know. */
    fun with(category: NotifyCategory, channel: NotifyChannel, on: Boolean): JsonObject {
        val all = stored.parts.orEmpty()
        return JsonObject(all + (category.key to JsonObject(all[category.key].parts.orEmpty() + (channel.key to JsonPrimitive(on)))))
    }
}
