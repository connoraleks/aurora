package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

// Messages: a club's chat and private messages between friends, as the database hands them out
// (src/domain/chat.ts). Who may read what is never decided here: a message comes without its words
// when it isn't yours to read yet, and its state says why.

@Serializable
enum class ChatState {
    /** Only this one has words. */
    @SerialName("open") Open,

    /** About a part you haven't reached. */
    @SerialName("covered") Covered,
    @SerialName("deleted") Deleted,

    /** Taken down by a club's admin. */
    @SerialName("hidden") Hidden;

    companion object {
        /** One that came after this version reads as hidden, never as empty words. */
        fun of(stored: String?): ChatState = when (stored) { "open" -> Open; "covered" -> Covered; "deleted" -> Deleted; else -> Hidden }
    }
}

/** Whether you can write in it, and why not. */
@Serializable
enum class ChatWriting {
    @SerialName("yes") Yes,
    @SerialName("not_friends") NotFriends,
    @SerialName("off_me") OffMe,
    @SerialName("off_them") OffThem,
    @SerialName("no") No;

    companion object {
        fun of(stored: String?): ChatWriting = when (stored) { "yes" -> Yes; "not_friends" -> NotFriends; "off_me" -> OffMe; "off_them" -> OffThem; else -> No }
    }
}

@Serializable
enum class ChatKind { @SerialName("club") Club, @SerialName("friends") Friends }

@Serializable
data class ChatBook(val id: String, val title: String, val authors: List<String>, @SerialName("cover_url") val coverUrl: String? = null) {
    companion object {
        fun of(stored: JsonElement?): ChatBook? = stored.parts?.let { one ->
            ChatBook(one["id"].text ?: return null, one["title"].text ?: return null, one["authors"].items.mapNotNull { it.text }, one["cover_url"].filled)
        }
    }
}

/** A book a message can be about, with how far you are in it. */
@Serializable
data class ChatPlace(val id: String, val title: String, val authors: List<String>, @SerialName("cover_url") val coverUrl: String? = null, val percent: Double) {
    val book: ChatBook get() = ChatBook(id, title, authors, coverUrl)

    companion object {
        fun of(stored: JsonElement?): ChatPlace? = ChatBook.of(stored)?.let { ChatPlace(it.id, it.title, it.authors, it.coverUrl, stored.parts?.get("percent").number ?: 0.0) }
    }
}

/** A line the club's own news adds to its chat. */
@Serializable
data class ChatEvent(
    val type: String, val title: String? = null, @SerialName("meeting_id") val meetingId: String? = null, @SerialName("starts_at") val startsAt: String? = null,
    @SerialName("book_id") val bookId: String? = null, val status: String? = null, /** A meeting that is gone: no time and no page of its own. */ val canceled: Boolean = false,
) {
    companion object {
        fun of(stored: JsonElement?): ChatEvent? = stored.parts?.let { one ->
            ChatEvent(one["type"].text ?: return null, one["title"].text, one["meeting_id"].text, one["starts_at"].text, one["book_id"].text, one["status"].text, one["canceled"].yes)
        }
    }
}

/** What a message answers, in short. */
@Serializable
data class ChatReply(val id: String, val state: ChatState, @SerialName("author_name") val authorName: String? = null, val body: String? = null) {
    companion object {
        fun of(stored: JsonElement?): ChatReply? = stored.parts?.let { one ->
            val state = ChatState.of(one["state"].text)
            ChatReply(one["id"].text ?: return null, state, one["author_name"].text, one["body"].text.takeIf { state == ChatState.Open })
        }
    }
}

@Serializable
data class ChatReaction(val kind: String, val count: Int, val mine: Boolean)

@Serializable
data class ChatMessage(
    val id: String, @SerialName("created_at") val at: String, /** "text", or "event" for the club's own news. */ val kind: String = "text", val state: ChatState = ChatState.Open,
    @SerialName("edited_at") val editedAt: String? = null, val author: Person? = null, val body: String? = null,
    /** The id it was sent under, on your own only. */ @SerialName("client_id") val clientId: String? = null, val event: ChatEvent? = null,
    /** Taken down for everyone but the club's admins, and you're one. */ val hidden: Boolean = false, val book: ChatBook? = null, val percent: Double? = null,
    /** Somebody other than its writer said it's a spoiler. */ @SerialName("covered_by_other") val coveredByOther: Boolean = false,
    /** About a book you don't have: you may read it anyway. */ @SerialName("can_reveal") val canReveal: Boolean = false,
    val reply: ChatReply? = null, val reactions: List<ChatReaction> = emptyList(),
) {
    val isEvent: Boolean get() = kind == "event"
    val authorName: String get() = author?.displayName ?: Chat.FORMER

    /** What its row is called from the moment it's sent. */
    val key: String get() = clientId ?: id

    companion object {
        /** Null for one this version can't read. */
        fun of(stored: JsonElement?): ChatMessage? = stored.parts?.let { one ->
            val state = ChatState.of(one["state"].text)
            ChatMessage(
                one["id"].text ?: return null, one["created_at"].text?.takeIf { MeetingTimes.moment(it) != null } ?: return null, one["kind"].text ?: return null, state,
                one["edited_at"].text, Person.of(one["author"]), one["body"].text.takeIf { state == ChatState.Open }, one["client_id"].text, ChatEvent.of(one["event"]), one["hidden"].yes,
                ChatBook.of(one["book"]), one["percent"].number, one["covered_by_other"].yes, one["can_reveal"].yes, ChatReply.of(one["reply"]),
                one["reactions"].items.mapNotNull { it.parts?.let { given -> ChatReaction(given["kind"].text ?: return@mapNotNull null, given["count"].number?.toInt() ?: return@mapNotNull null, given["mine"].yes) } },
            )
        }
    }
}

@Serializable
data class ChatClub(val id: String, val name: String, val role: ClubRole, val members: Int, /** What it reads now. */ val book: ChatBook? = null) {
    companion object {
        fun of(stored: JsonElement?): ChatClub? = stored.parts?.let { one ->
            val role = when (one["role"].text) { "owner" -> ClubRole.Owner; "admin" -> ClubRole.Admin; else -> ClubRole.Member }
            ChatClub(one["id"].text ?: return null, one["name"].text ?: return null, role, one["members"].number?.toInt() ?: 0, ChatBook.of(one["book"]))
        }
    }
}

@Serializable
data class Conversation(
    val id: String, val kind: ChatKind, /** When something was last said. */ val at: String, val muted: Boolean = false, val unread: Int = 0, val writing: ChatWriting = ChatWriting.Yes,
    val last: ChatMessage? = null, val club: ChatClub? = null, val friend: Person? = null, /** What a message can be about, once it's open. */ val books: List<ChatPlace> = emptyList(),
) {
    val isClub: Boolean get() = kind == ChatKind.Club
    val name: String get() = club?.name ?: friend?.displayName ?: Chat.FORMER

    /** What of it counts as new: a muted one is never. */
    val waits: Int get() = if (muted) 0 else unread

    companion object {
        fun of(stored: JsonElement?): Conversation? = stored.parts?.let { one ->
            val kind = when (one["kind"].text) { "club" -> ChatKind.Club; "friends" -> ChatKind.Friends; else -> return null }
            Conversation(
                one["id"].text ?: return null, kind, one["at"].text ?: return null, one["muted"].yes, one["unread"].number?.toInt()?.coerceAtLeast(0) ?: 0, ChatWriting.of(one["writing"].text),
                ChatMessage.of(one["last"]), ChatClub.of(one["club"]), Person.of(one["friend"]), one["books"].items.mapNotNull(ChatPlace::of),
            )
        }
    }
}

/** Where the page before one starts. */
@Serializable
data class ChatFrom(val before: String, @SerialName("before_id") val beforeId: String)

/** A page of it, the newest first. Nothing is [next] at the very beginning. */
@Serializable
data class ChatPage(val messages: List<ChatMessage>, val next: ChatFrom? = null) {
    companion object {
        fun of(stored: JsonElement?): ChatPage? = stored.parts?.let { one ->
            val next = one["next"].parts?.let { from -> ChatFrom(from["before"].text ?: return@let null, from["before_id"].text ?: return@let null) }
            ChatPage(one["messages"].items.mapNotNull(ChatMessage::of), next)
        }
    }
}

/** What an open chat holds: the oldest first, and where the messages before them start. */
@Serializable
data class LoadedChat(val messages: List<ChatMessage>, val next: ChatFrom? = null) {
    /**
     * With the newest [page], asked again. It is the truth from its first message on, so what was edited, deleted
     * or blocked since changes too, and older ones stay. When it doesn't reach back to them, more came in than a
     * page holds: then it's all there is.
     */
    fun latest(page: ChatPage): LoadedChat {
        val fresh = of(page)
        val from = page.next ?: return fresh
        val newest = messages.lastOrNull()
        return if (newest == null || newest.isBefore(from)) fresh else LoadedChat(messages.filter { it.isBefore(from) } + fresh.messages, next)
    }

    /** With the [page] before the oldest. */
    fun older(page: ChatPage): LoadedChat = messages.map { it.id }.toSet().let { known -> LoadedChat(of(page).messages.filter { it.id !in known } + messages, page.next) }

    /** What starts the page to ask for so that [id] is in it again. Null when it's in the newest, or not here at all. */
    fun around(id: String): ChatFrom? = messages.indexOfFirst { it.id == id }.takeIf { it >= 0 && it < messages.size - Chat.PAGE }?.let { messages[it + 1] }?.let { ChatFrom(it.at, it.id) }

    /** With what's in the [page] as it is now. Nothing is added. */
    fun again(page: ChatPage): LoadedChat = page.messages.associateBy { it.id }.let { now -> copy(messages = messages.map { now[it.id] ?: it }) }

    private fun ChatMessage.isBefore(from: ChatFrom) = at < from.before || at == from.before && id < from.beforeId

    companion object {
        fun of(page: ChatPage) = LoadedChat(page.messages.reversed(), page.next)
    }
}
