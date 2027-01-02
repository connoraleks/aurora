package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

// A shelf's own page, for whoever may open it, and the shelves friends shared (src/domain/shelves.ts).
// The database decides who that is, and leaves private books out.

/** Who's looking: whose it is, somebody who can see their library, somebody who only has the link, or nobody in particular. */
enum class ShelfViewer(val key: String) { Owner("owner"), Friend("friend"), Link("link"), Guest("guest") }

/** A shelf as its page shows it, or in Activity, with its first books. */
@Serializable
data class SharedShelf(
    val id: String, val name: String, val description: String? = null, val numbered: Boolean = false, val audience: ShelfAudience = ShelfAudience.Library,
    /** When it was shared with friends, as the database writes it. */
    val sharedAt: String? = null,
    val owner: Person, val viewer: ShelfViewer, val count: Int,
    /** How many of them you've read, and how many aren't in your library. Null on your own. */
    val myRead: Int? = null, val missing: Int? = null,
    val books: List<Entry> = emptyList(), val copiedFrom: CopiedFrom? = null,
    val cheers: List<GivenCheer> = emptyList(), val replyCount: Int = 0, val lastReply: Last? = null,
    val replies: List<Said> = emptyList(), val canAnswer: Boolean = false,
    /** Books that wait for the owner's answer: all of them on your own, yours on a friend's. */
    val suggestions: List<Suggested> = emptyList(),
    /** How many friends saved a copy of yours, and who did last. */
    val copies: Copies? = null,
) {
    /** A book on it. [copyId] is the owner's copy, for the owner alone. */
    @Serializable
    data class Entry(val copyId: String?, val book: SpaceBook, val note: String? = null, val suggestedBy: Person? = null, val mine: Mine? = null)

    /** Your own copy, of any edition. */
    @Serializable
    data class Mine(val status: String, val percent: Double)

    /** Whose it was copied from, and that shelf while you can still open it. */
    @Serializable
    data class CopiedFrom(val owner: Person?, val shelfId: String?, val name: String?)

    @Serializable
    data class Last(val authorId: String, val authorName: String, val body: String, val at: String)

    @Serializable
    data class Said(val id: String, val author: Person, val body: String, val at: String)

    @Serializable
    data class Suggested(val id: String, val from: Person?, val book: SpaceBook, val note: String?, val at: String)

    @Serializable
    data class Copies(val count: Int, val latestName: String?)

    /** Without anything of whoever is [blocked]. */
    fun without(blocked: Set<String>): SharedShelf {
        if (blocked.isEmpty()) return this
        val left = replies.filter { it.author.id !in blocked }
        return copy(
            books = books.map { if (it.suggestedBy?.id in blocked) it.copy(suggestedBy = null) else it }, copiedFrom = copiedFrom?.let { if (it.owner?.id in blocked) CopiedFrom(null, null, null) else it },
            cheers = cheers.filter { it.from !in blocked }, replies = left, replyCount = replyCount - (replies.size - left.size), lastReply = lastReply?.takeIf { it.authorId !in blocked },
            suggestions = suggestions.filter { it.from?.id !in blocked },
        )
    }

    /** As it stands in Activity. */
    fun row(): SharedShelf = copy(books = books.take(SharedShelves.COVERS), replies = emptyList(), suggestions = emptyList())

    companion object {
        /** Null for anything that isn't a shelf. */
        fun of(stored: JsonElement?): SharedShelf? = stored.parts?.let { one ->
            val books = one["books"].items.mapNotNull { row ->
                val entry = row.parts
                Entry(
                    entry?.get("entry_id").text, SpaceBook.of(entry?.get("book")) ?: return@mapNotNull null, entry?.get("note").text, Person.of(entry?.get("suggested_by")),
                    entry?.get("mine").parts?.let { Mine(it["status"].text.orEmpty(), it["percent"].number ?: 0.0) },
                )
            }
            SharedShelf(
                one["id"].filled ?: return null, one["name"].filled ?: return null, one["description"].text, one["numbered"].yes, ShelfAudience.of(one["visibility"].text), one["shared_at"].text,
                Person.of(one["owner"]) ?: return null, ShelfViewer.entries.find { it.key == one["viewer"].text } ?: return null, one["count"].number?.toInt() ?: books.size, one["my_read"].number?.toInt(), one["missing"].number?.toInt(),
                books, one["copied_from"].parts?.let { from -> CopiedFrom(Person.of(from["owner"]), from["shelf"].parts?.get("id").text, from["shelf"].parts?.get("name").text) },
                one["cheers"].items.mapNotNull { GivenCheer(it.parts?.get("emoji").text ?: return@mapNotNull null, it.parts?.get("from_user").text ?: return@mapNotNull null) }, one["reply_count"].number?.toInt() ?: 0,
                one["last_reply"].parts?.let { last -> Last(last["author_id"].text.orEmpty(), last["author_name"].text ?: return@let null, last["body"].text.orEmpty(), last["created_at"].text.orEmpty()) },
                one["replies"].items.mapNotNull { row ->
                    val said = row.parts
                    Said(said?.get("id").text ?: return@mapNotNull null, Person.of(said?.get("author")) ?: return@mapNotNull null, said?.get("body").text.orEmpty(), said?.get("created_at").text.orEmpty())
                },
                one["can_answer"].yes,
                one["suggestions"].items.mapNotNull { row ->
                    val asked = row.parts
                    Suggested(asked?.get("id").text ?: return@mapNotNull null, Person.of(asked?.get("from")), SpaceBook.of(asked?.get("book")) ?: return@mapNotNull null, asked?.get("note").text, asked?.get("created_at").text.orEmpty())
                },
                one["copies"].parts?.let { Copies(it["count"].number?.toInt() ?: 0, it["latest_name"].text) },
            )
        }

        fun all(stored: JsonElement?): List<SharedShelf> = stored.items.mapNotNull(::of)
    }
}

object SharedShelves {
    /** The longest reply under one, and the longest note on a book or reason for suggesting it. */
    const val REPLY = 1000
    const val NOTE = 280

    /** Books before "Show all", and covers in Activity. */
    const val SHOWN = 8
    const val COVERS = 5

    /** "12 books · numbered" */
    fun facts(shelf: SharedShelf): String = listOfNotNull(Words.counted(shelf.count, "book"), "numbered".takeIf { shelf.numbered }).joinToString(" · ")

    /** "You've read 7 of 12". Null on your own, and with nothing on it. */
    fun progress(shelf: SharedShelf): String? {
        val read = shelf.myRead ?: return null
        return when {
            shelf.count <= 0 -> null
            read < shelf.count -> "You've read ${Words.formatCount(read)} of ${Words.formatCount(shelf.count)}"
            shelf.count == 1 -> "You've read it"
            else -> "You've read all ${Words.formatCount(shelf.count)}"
        }
    }

    /** In Activity: "12 books · you've read 7". */
    fun feedFacts(shelf: SharedShelf): String {
        val read = shelf.myRead ?: 0
        return listOfNotNull(Words.counted(shelf.count, "book"), if (read <= 0) null else if (read >= shelf.count) "you've read them all" else "you've read ${Words.formatCount(read)}").joinToString(" · ")
    }

    /** "+7" after the covers. */
    fun more(shelf: SharedShelf): String? = (shelf.count - shelf.books.size).takeIf { it > 0 }?.let { "+${Words.formatCount(it)}" }

    fun addMissing(missing: Int?): String? = missing?.takeIf { it > 0 }?.let { "Add ${Words.formatCount(it)} to Want to read" }

    fun added(count: Int): String = if (count <= 0) "They're all in your library already." else "Added ${Words.counted(count, "book")} to Want to read."

    /** Where a book of somebody else's shelf stands in your library. Null for one you don't have. */
    fun mark(mine: SharedShelf.Mine?): String? = when (mine?.status) {
        null -> null
        "finished" -> "Read"
        "reading" -> "Reading, ${Percent.text(mine.percent)}"
        "did_not_finish" -> "Set aside"
        else -> "On your list"
    }

    /** Under "Who can see it". */
    fun line(audience: ShelfAudience): String = when (audience) {
        ShelfAudience.Library -> "Starts the same as your library."
        ShelfAudience.Private -> "Nobody else can open it."
        ShelfAudience.Link -> "Opens without an account too. Never a private book."
    }

    /** Who that is. Your [library] is seen by who it says, once that's known. */
    fun said(audience: ShelfAudience, library: WhoSees?): String = if (audience == ShelfAudience.Library && library != null) library.audience else audience.label

    /** Nobody else can open it. */
    fun closed(audience: ShelfAudience, library: WhoSees?): Boolean = audience == ShelfAudience.Private || audience == ShelfAudience.Library && library == WhoSees.OnlyMe

    /** In place of the ways to share one. */
    fun closedNote(audience: ShelfAudience): String =
        if (audience == ShelfAudience.Private) "Only you can open this shelf, so there is nothing to share yet."
        else "Your library is set to Only me, so this shelf is too. Pick “${ShelfAudience.Link.label}” to share it anyway."

    /** "Shared Dec 27. 4 cheers, 2 replies, and Maya saved a copy." [day] is when that was. */
    fun status(shelf: SharedShelf, day: String): String? {
        if (shelf.sharedAt == null) return null
        val copies = shelf.copies?.count ?: 0
        val parts = listOfNotNull(
            if (shelf.cheers.isEmpty()) null else Words.counted(shelf.cheers.size, "cheer"), if (shelf.replyCount <= 0) null else Words.counted(shelf.replyCount, "reply", "replies"),
            if (copies <= 0) null else if (copies == 1) "${Words.firstName(shelf.copies?.latestName ?: "A friend")} saved a copy" else "${Words.formatCount(copies)} friends saved a copy",
        )
        val came = if (parts.size < 2) parts.firstOrNull() else "${parts.dropLast(1).joinToString()}, and ${parts.last()}"
        return "Shared $day." + came?.let { " ${it.replaceFirstChar(Char::uppercaseChar)}." }.orEmpty()
    }

    fun copiedFrom(from: SharedShelf.CopiedFrom): String = from.owner?.let { "Saved from ${Words.firstName(it.displayName)}'s shelf" } ?: "Saved from a friend's shelf"

    /** What a friend you send it to gets. */
    fun message(name: String, address: String): String = "My shelf \"$name\": $address"

    // What the database refuses, by the name in its [message]

    fun shareError(message: String?): String = when {
        message.has("shelf_empty") -> "Put a book on the shelf first. A private book doesn't count."
        message.has("shelf_private") -> "A shelf only you can see can't be shared. Change who can see it first."
        else -> "Couldn't share the shelf. Try again."
    }

    fun replyError(message: String?): String = when {
        message.has("shelf_reply_rate_limit") -> "You've written a lot of replies today. Try again tomorrow."
        message.has(NOT_FOUND) -> GONE
        message.has("shelf_replies_body_length") -> "Replies can be ${Words.formatCount(REPLY)} characters at most."
        else -> "Couldn't post your reply. Try again."
    }

    /** [owner] is whose shelf it is, by their first name. */
    fun suggestionError(message: String?, owner: String): String = when {
        message.has(SUGGESTED_ALREADY) -> "You've suggested that one already. $owner decides whether it goes on."
        message.has("shelf_suggestion_on_shelf") -> "That book is on the shelf already."
        message.has("shelf_suggestion_rate_limit") -> "You've made a lot of suggestions today. Try again tomorrow."
        message.has("shelf_suggestion_full") -> "$owner has a lot of suggestions to look at. Try again later."
        message.has("shelf_suggestions_note") -> "Keep the reason under $NOTE characters."
        message.has(NOT_FOUND) -> GONE
        else -> "Couldn't send your suggestion. Try again."
    }

    fun copyError(message: String?): String = when {
        message.has("up to 100") -> "You can have up to 100 shelves. Delete one to save a copy."
        message.has("shelf_copy_name") -> "Rename one of your copies of this shelf first."
        message.has(NOT_FOUND) -> GONE
        else -> "Couldn't save a copy. Try again."
    }

    /** Under the replies when there are none. [owner] is whose shelf it is, by their first name. */
    fun noReplies(mine: Boolean, canAnswer: Boolean, owner: String): String =
        if (mine) "Nothing yet. Friends who open your shelf can answer here." else if (canAnswer) "Be the first to tell $owner what you think." else "Nothing yet."

    const val SUGGESTED_ALREADY = "shelf_suggestions_once"
    private const val NOT_FOUND = "shelf not found"
    private const val GONE = "That shelf isn't there anymore."
    private fun String?.has(name: String) = this?.contains(name) == true
}
