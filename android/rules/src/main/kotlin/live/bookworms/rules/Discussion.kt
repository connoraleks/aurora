package live.bookworms.rules

import kotlin.math.ceil
import kotlin.math.min
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** What somebody said in a club about its book, tagged with where in the book that is: nobody reads it before they're there. A row of COMMENT_COLUMNS (src/lib/reads.ts). */
@Serializable
data class Comment(
    val id: String,
    @SerialName("parent_id") val parentId: String? = null,
    @SerialName("passage_id") val passageId: String? = null,
    /** Nobody, once the account is gone. */
    @SerialName("author_id") val authorId: String? = null,
    val body: String,
    @SerialName("anchor_percent") val anchor: Double,
    @SerialName("anchor_label") val label: String? = null,
    @SerialName("created_at") val at: String,
    @SerialName("edited_at") val editedAt: String? = null,
    @SerialName("deleted_at") val deletedAt: String? = null,
    /** By an admin, who still sees it, as its writer does. */
    @SerialName("hidden_at") val hiddenAt: String? = null,
    val author: Author? = null,
    val reactions: List<Given> = emptyList(),
) {
    @Serializable
    data class Author(val username: String, @SerialName("display_name") val name: String, @SerialName("avatar_url") val avatarUrl: String? = null)

    val deleted get() = deletedAt != null
}

/** Somebody's reaction to a comment. */
@Serializable
data class Given(val kind: String, @SerialName("user_id") val userId: String)

/** How many gave a reaction, and whether you did. */
@Serializable
data class Tally(val kind: String, val count: Int, val mine: Boolean)

/** A comment with its replies, oldest first. An [orphan] answers one that isn't yours to see. */
data class Talked(val comment: Comment, val replies: List<Comment>, val orphan: Boolean)

/** What's new while you're here: what was said after [since], and what your reading opened past [unlockedFrom]. */
@Serializable
data class LastHere(@SerialName("new_since") val since: String? = null, @SerialName("unlocked_from") val unlockedFrom: Double? = null)

/** How a club's discussion is arranged and worded (src/domain/discussion.ts and spoilers.ts). Who reads what, the database decides. */
object Discussion {
    /** As many characters as the database takes. */
    const val MOST = 4000

    /** By what the database calls them. */
    val REACTIONS = linkedMapOf("love" to "Love", "laugh" to "Laugh", "same" to "Same", "wow" to "Wow")

    fun threads(comments: List<Comment>): List<Talked> {
        val byId = comments.associateBy { it.id }
        fun root(comment: Comment): Comment {
            var at = comment
            val seen = HashSet<String>()
            while (seen.add(at.id)) at = at.parentId?.let(byId::get) ?: break
            return at
        }
        return comments.groupBy(::root).map { (root, all) -> Talked(root, all.filter { it.id != root.id && !it.deleted }.sortedBy { it.at }, orphan = root.parentId != null) }
            // A deleted one only keeps the place of what answered it.
            .filter { !it.comment.deleted || it.replies.isNotEmpty() }
            .sortedWith(compareBy({ it.comment.anchor }, { it.comment.at }))
    }

    /** "Start", "34%" or "The end". */
    fun place(anchor: Double): String = if (anchor <= 0) "Start" else if (anchor >= 100) "The end" else Percent.text(anchor)

    /** On a comment: the chapter it was tagged with, else the percent. */
    fun chip(anchor: Double, label: String?): String = label?.trim()?.ifEmpty { null } ?: place(anchor)

    /** It opens for who finished this chapter: at [anchor], never early. [current]: the one you're in. */
    @Serializable
    data class ChapterChoice(val title: String, val anchor: Int, val current: Boolean)

    /** [selected] is the one it starts on, and -1 without any. */
    @Serializable
    data class Choices(val choices: List<ChapterChoice>, val selected: Int)

    /** The chapters a reply can be tagged with: those you've reached, from where it may open at the earliest, the [floor]. */
    fun chapterChoices(chapters: List<Chapter>, percent: Double, floor: Double): Choices {
        val reached = chapters.filter { it.startPercent <= percent }
        val earliest = min(100.0, ceil(floor))
        val choices = reached.map { ChapterChoice(it.title, Percent.reach(it.endPercent), it === reached.last() && percent < 100) }.filter { it.anchor >= earliest }
        return Choices(choices, if (choices.isEmpty()) -1 else if (floor > 0) 0 else choices.lastIndex)
    }

    fun isNew(comment: Comment, news: LastHere, me: String): Boolean {
        if (comment.authorId == me || comment.deleted) return false
        if (news.since != null && Days.instant(comment.at) > Days.instant(news.since)) return true
        return opened(comment, news, me)
    }

    private fun opened(comment: Comment, news: LastHere, me: String) = comment.authorId != me && !comment.deleted && news.unlockedFrom != null && comment.anchor > news.unlockedFrom

    /** "4 comments unlocked since you were last here", or null when your reading opened none. */
    fun unlocked(comments: List<Comment>, news: LastHere, me: String): String? =
        comments.count { opened(it, news, me) }.takeIf { it > 0 }?.let { "${Words.counted(it, "comment")} unlocked since you were last here" }

    /** Each of them, also the ones nobody gave. */
    fun tally(given: List<Given>, me: String): List<Tally> = REACTIONS.keys.map { kind ->
        val of = given.filter { it.kind == kind }
        Tally(kind, of.size, of.any { it.userId == me })
    }

    /** The database's no ([code] 42501) means that you aren't in the club anymore. */
    fun postProblem(code: String?): String = "Couldn't post that. ${if (code == "42501") "Are you still in this club?" else "Try again."}"

    /** "4 comments further ahead, the next at 51%. Keep reading to unlock." */
    fun locked(count: Int, next: Double?): String? =
        if (count <= 0) null else "${Words.counted(count, "comment")} further ahead${next?.let { ", the next at ${Percent.reach(it)}%" }.orEmpty()}. Keep reading to unlock."

    /** How far you read of it, as the database sees it: all of it once you finished, or without the spoiler [shield]. */
    fun reached(percent: Double, status: String, shield: Boolean): Double = if (status == "finished" || !shield) 100.0 else percent
}
