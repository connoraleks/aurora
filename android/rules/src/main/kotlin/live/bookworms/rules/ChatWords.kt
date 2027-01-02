package live.bookworms.rules

import java.time.ZoneId

/** How a chat puts it, the same as the website (src/domain/chat.ts) and the iPhone app (Domain/Chat.swift). */
object Chat {
    /** The longest message (messages_body). */
    const val LIMIT = 2000
    const val PAGE = 50
    const val LIST = 30
    const val FORMER = "Former member"

    /** For a kind that came after this version. */
    private const val NEWS = "News from the club"

    /** In a covered message's place. */
    fun coverLine(title: String, percent: Double): String = "About $title. Opens when you ${if (percent >= 100) "finish it" else if (percent <= 0) "start it" else "reach ${Percent.reach(percent)}%"}."

    /** Under the book picked for the message you write. */
    fun coverHint(percent: Double): String = "Covered for anyone who ${if (percent >= 100) "hasn't finished" else if (percent <= 0) "doesn't have it" else "hasn't reached ${Percent.reach(percent)}%"}"

    /** Where you are in a book you can pick. */
    fun placeLine(percent: Double): String = if (percent >= 100) "You've finished it" else if (percent > 0) "You're at ${Percent.text(percent)}" else "Not started"

    /** In place of a message, or of what a reply quotes, when it can't be read. */
    fun gone(state: ChatState): String = when (state) {
        ChatState.Open -> ""
        ChatState.Covered -> "About a part you haven't reached"
        ChatState.Deleted -> "Message deleted"
        ChatState.Hidden -> "Hidden by a club admin"
    }

    /** The line under its name in the list. [filter]: swear words of others are covered. */
    fun preview(one: Conversation, me: String, filter: Boolean, zone: ZoneId): String {
        val last = one.last ?: return "No messages yet"
        val mine = last.author?.id == me
        val name = if (mine) "You" else last.authorName
        if (last.isEvent) return last.event?.let { eventLine(it, name, zone) } ?: NEWS
        return when (last.state) {
            ChatState.Deleted, ChatState.Hidden -> gone(last.state)
            ChatState.Covered -> "${if (one.isClub) "$name wrote" else "Wrote"} about ${last.book?.title ?: "a book"}"
            ChatState.Open -> shown(last, mine, filter).replace(SPACES, " ").let { if (mine || one.isClub) "$name: $it" else it }
        }
    }

    /** As JavaScript counts them. */
    private val SPACES = Regex("[\\s\\u000B\\u00A0\\u1680\\u2000-\\u200A\\u2028\\u2029\\u202F\\u205F\\u3000\\uFEFF]+")

    /** Its words, with swear words covered in other people's. */
    fun shown(message: ChatMessage, mine: Boolean, filter: Boolean): String = message.body.orEmpty().let { if (mine) it else WordFilter.shown(it, filter) }

    fun eventLine(event: ChatEvent, name: String, zone: ZoneId): String {
        val title = event.title.orEmpty()
        return when (event.type) {
            "meeting" -> "$name scheduled ${title.ifEmpty { "a meeting" }}" + if (event.canceled) ", now canceled" else event.startsAt?.let { ", ${MeetingTimes.text(it, zone.id)}" }.orEmpty()
            "nominating" -> "Nominations are open for ${title.ifEmpty { "the next book" }}"
            "voting" -> "Voting is open for ${title.ifEmpty { "the next book" }}"
            "poll" -> "$name started a poll: $title"
            "book" -> when (event.status) {
                "current" -> "The club is now reading $title"
                "finished" -> "$name added $title to past books"
                else -> "$name added $title to the reading list"
            }
            "joined" -> "$name joined"
            else -> NEWS
        }
    }

    /** The website's page it leads to. */
    fun eventHref(event: ChatEvent, clubId: String, author: Person?): String? = when (event.type) {
        "meeting" -> "/clubs/$clubId/meetings" + event.meetingId?.let { "/$it" }.orEmpty()
        "nominating", "voting" -> "/clubs/$clubId/vote"
        "poll" -> "/clubs/$clubId/polls"
        "book" -> event.bookId?.let { "/books/$it" }
        "joined" -> author?.let { "/people/${it.username}" }
        else -> null
    }

    fun eventPlace(event: ChatEvent, clubId: String, author: Person?): AppPlace? = eventHref(event, clubId, author)?.let(AppPlace::of)

    /** Where you'd write, when you can't. */
    fun writingNote(writing: ChatWriting, name: String): String? = when (writing) {
        ChatWriting.Yes -> null
        ChatWriting.NotFriends -> "You and $name aren't friends on Book Worms, so you can't message each other."
        ChatWriting.OffMe -> "You turned messages off in Settings."
        ChatWriting.OffThem -> "$name isn't taking messages right now."
        ChatWriting.No -> "You can't write here anymore."
    }

    /** Why it wasn't sent, by the database's [code] when it has a reason of its own. */
    fun sendProblem(code: String?, offline: Boolean): String = when (code) {
        "54000" -> "That's a lot of messages at once. Wait a moment, then try again."
        "42501" -> "You can't write here right now."
        "P0002" -> "The message you replied to is gone."
        else -> "Not sent. ${if (offline) "You're not connected." else "Try again."}"
    }

    /** Above the first message. */
    fun intro(one: Conversation): String =
        (if (one.isClub) "This is the start of ${one.name}'s chat. Members can read all of it." else "This is the start of your messages with ${one.name}. Only the two of you can read them.") +
            " Pick a book with the book button to keep a message covered until the other${if (one.isClub) "s get" else " gets"} there."

    /** Under its name: only what the name doesn't say. [short] leaves the members out where there's a book to name. */
    fun subtitle(one: Conversation, short: Boolean): String? = line(
        one.club?.let { if (short && it.book != null) null else Words.counted(it.members, "member") },
        one.club?.book?.let { "Reading ${it.title}" },
        "Muted".takeIf { one.muted },
    )

    /** After your tap on one, before the database has answered. */
    fun toggled(reactions: List<ChatReaction>, kind: String, on: Boolean): List<ChatReaction> {
        val was = reactions.find { it.kind == kind } ?: return if (on) reactions + ChatReaction(kind, 1, true) else reactions
        if (was.mine == on) return reactions
        return reactions.mapNotNull { one -> if (one !== was) one else one.copy(count = one.count + if (on) 1 else -1, mine = on).takeIf { it.count > 0 } }
    }

    /** What a report of a message takes along. */
    fun reportNote(inClub: Boolean): String =
        if (inClub) "The club's admins will see this message. The Book Worms team will also see up to five before it." else "The Book Worms team will see this message and up to five before it."

    /** Under a message, when there's something to add to it. */
    fun foot(message: ChatMessage): String? = line("Edited".takeIf { message.editedAt != null }, "Hidden from the club".takeIf { message.hidden && message.state == ChatState.Open })

    private fun line(vararg parts: String?): String? = parts.filterNotNull().joinToString(" · ").ifEmpty { null }
}
