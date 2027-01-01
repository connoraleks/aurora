package live.bookworms.rules

import kotlin.math.floor
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** A spot in a club's book that somebody commented on or reacted to. Nobody sees anything on it before its end, the [anchor]. */
@Serializable
data class Passage(
    val id: String,
    /** "text", "pages", "chapter" or "audio". */
    val kind: String,
    /** The words picked, for a text. */
    val quote: String? = null,
    /** The chapter it's in, or that it is. */
    val label: String? = null,
    @SerialName("from_percent") val from: Double,
    @SerialName("anchor_percent") val anchor: Double,
    @SerialName("created_at") val at: String,
    val reactions: List<Tally> = emptyList(),
) {
    /** With your emoji given or taken back. */
    fun reacting(kind: String, on: Boolean): Passage {
        val there = reactions.find { it.kind == kind } ?: return if (on) copy(reactions = reactions + Tally(kind, 1, true)) else this
        if (there.mine == on) return this
        val now = there.copy(count = there.count + if (on) 1 else -1, mine = on)
        return copy(reactions = reactions.mapNotNull { if (it !== there) it else now.takeIf { now.count > 0 } })
    }
}

/** An entry of the discussion: a passage with what was said about it, or one thread by itself. */
data class TalkItem(val passage: Passage?, val threads: List<Talked>)

@Serializable
enum class SpotKind(val key: String) {
    @SerialName("text") Text("text"),
    @SerialName("pages") Pages("pages"),
    @SerialName("chapter") Chapter("chapter"),
    @SerialName("audio") Audio("audio"),

    /** The discussion itself, at a percent. */
    @SerialName("book") Book("book");

    companion object {
        fun of(key: String): SpotKind? = entries.find { it.key == key }
    }
}

/** What a comment that's being written is about. [label] is the chapter it's in. */
@Serializable
data class Spot(val kind: SpotKind, val from: Double, val to: Double, val label: String?)

/** One of the things to write about. Without a [spot] it needs more: the pages, or a percent. */
@Serializable
data class About(val key: String, val label: String, val spot: Spot?)

/** Passages arranged and worded (src/domain/passages.ts). */
object Passages {
    data class Emoji(val kind: String, val emoji: String, val label: String)

    /** Those the database takes, in their order. */
    val EMOJI = listOf(
        Emoji("love", "❤️", "Love"), Emoji("laugh", "😂", "Funny"), Emoji("wow", "😮", "Wow"), Emoji("sad", "😢", "Sad"), Emoji("fire", "🔥", "Fire"), Emoji("hmm", "🤔", "Hmm"),
        Emoji("cry", "😭", "Sobbing"), Emoji("angry", "😡", "Angry"), Emoji("scared", "😱", "Scared"), Emoji("clap", "👏", "Applause"), Emoji("heart_eyes", "😍", "Adore"), Emoji("skull", "💀", "Dead"),
        Emoji("eyes", "👀", "Eyes"), Emoji("broken", "💔", "Heartbroken"), Emoji("party", "🎉", "Celebrate"), Emoji("sparkle", "✨", "Beautiful"), Emoji("agree", "💯", "Agree"),
    )

    /** "Page 112", "Pages 108 to 109" of your own copy, else a percent. */
    private fun pages(from: Double, to: Double, pages: Int?): String {
        if (pages == null || pages <= 0) return Percent.text(to)
        val last = maxOf(1, page(to, pages))
        val first = minOf(last, page(from, pages) + 1)
        return if (first == last) "Page $last" else "Pages $first to $last"
    }

    private fun page(percent: Double, pages: Int) = floor(percent / 100 * pages + 0.5).toInt()

    /** What a passage without words is about, with the [pages] of your copy. */
    fun place(passage: Passage, pages: Int?): String = when {
        passage.kind == "chapter" && passage.label != null -> passage.label
        passage.kind == "audio" -> "Heard at ${Percent.text(passage.anchor)}"
        else -> pages(passage.from, passage.anchor, pages)
    }

    /** In book order, with the threads about a passage under it. */
    fun arrange(threads: List<Talked>, passages: List<Passage>): List<TalkItem> {
        val known = passages.mapTo(HashSet()) { it.id }
        val (under, alone) = threads.partition { it.comment.passageId in known }
        val about = under.groupBy { it.comment.passageId }
        class At(val percent: Double, val since: String, val item: TalkItem)
        val items = alone.map { At(it.comment.anchor, it.comment.at, TalkItem(null, listOf(it))) } + passages.mapNotNull { passage ->
            val said = about[passage.id].orEmpty().sortedBy { it.comment.at }
            // Whose only comment was deleted has nothing to show.
            if (said.isEmpty() && passage.reactions.isEmpty()) null else At(passage.anchor, passage.at, TalkItem(passage, said))
        }
        return items.sortedWith(compareBy(At::percent, At::since)).map { it.item }
    }

    private fun label(chapters: List<Chapter>, percent: Double): String? = Chapters.at(chapters, percent)?.takeIf { percent <= it.endPercent }?.title

    /** Pages of your copy. It ends where logging the last of them would put you. */
    fun pagesSpot(first: Int, last: Int, pages: Int, chapters: List<Chapter>): Spot {
        fun percent(page: Int) = Percent.clamp(page.toDouble() / maxOf(1, pages) * 100)
        val to = percent(maxOf(first, last))
        return Spot(SpotKind.Pages, percent(minOf(first, last) - 1), to, label(chapters, to))
    }

    fun percentSpot(percent: Double, chapters: List<Chapter>): Spot =
        if (percent <= 0 || percent >= 100) Spot(SpotKind.Book, percent, percent, null) else Spot(SpotKind.Pages, percent, percent, label(chapters, percent))

    /** What a new comment can be about: where you are, which comes first, pages you name, or a chapter you've reached, the latest first. */
    fun about(chapters: List<Chapter>, percent: Double, pages: Int?): List<About> {
        val page = if (pages == null) 0 else page(percent, pages)
        val here = when {
            percent >= 100 -> About("here", "The whole book", percentSpot(100.0, chapters))
            percent <= 0 -> About("here", "The start", percentSpot(0.0, chapters))
            page > 0 -> About("here", "Page $page, where I am", pagesSpot(page, page, pages!!, chapters).let { it.copy(to = maxOf(percent, it.to)) })
            else -> About("here", "${Percent.text(percent)}, where I am", percentSpot(percent, chapters))
        }
        return listOf(here, if (pages != null && pages > 0) About("pages", "A page or pages", null) else About("percent", "Another place", null)) +
            chapters.filter { it.startPercent <= percent }.reversed().map { About("chapter-${it.index}", it.title, Spot(SpotKind.Chapter, it.startPercent, it.endPercent, it.title)) }
    }

    /** When the others get to read it. Rounded up, so that it has opened by the time their app says so. */
    fun opens(kind: SpotKind, to: Double): String = when {
        to <= 0 -> "Everyone in the club can read this."
        kind == SpotKind.Text -> "Opens for each person once they've read this sentence."
        kind == SpotKind.Audio -> "Opens for each person at ${Percent.reach(to)}%, in their book or their audio."
        to >= 100 -> "Opens for each person once they finish the book."
        kind == SpotKind.Chapter -> "Opens for each person once they finish this chapter."
        else -> "Opens for each person at ${Percent.reach(to)}%."
    }
}
