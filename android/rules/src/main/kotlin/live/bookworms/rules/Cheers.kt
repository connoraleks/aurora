package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** The three ways to cheer somebody on, in the order they stand (src/domain/social.ts). */
@Serializable
enum class Cheer(val key: String, val emoji: String, val label: String) {
    @SerialName("clap") Clap("clap", "👏", "Applause"),
    @SerialName("fire") Fire("fire", "🔥", "On fire"),
    @SerialName("party") Party("party", "🎉", "Celebrate");

    companion object {
        fun of(key: String): Cheer? = entries.find { it.key == key }
    }
}

/** A cheer on something, by its kind's key and who gave it. */
@Serializable
data class GivenCheer(val emoji: String, @SerialName("from_user") val from: String)

data class CheerCount(val cheer: Cheer, val count: Int, val mine: Boolean)

/** A log of yours that was cheered. */
@Serializable
data class CheeredLog(val id: Long, val percent: Double, val book: FriendBook? = null)

/** A book of yours that was cheered because you finished it, or for what you thought of it. */
@Serializable
data class CheeredCopy(val id: String, val part: ReviewPart = ReviewPart.Finish, val book: FriendBook? = null)

/** An achievement of yours that was cheered. */
@Serializable
data class CheeredTrophy(val id: Long, val key: String)

/** A shelf of yours that was cheered. */
@Serializable
data class CheeredShelf(val id: String, val name: String)

/** A cheer somebody gave you. */
@Serializable
data class ReceivedCheer(val from: Person, val cheer: Cheer, val at: String, val log: CheeredLog? = null, val copy: CheeredCopy? = null, val trophy: CheeredTrophy? = null, val shelf: CheeredShelf? = null) {
    /** What it's about. The same thing has the same one. */
    val key: String? get() = log?.let { "e:${it.id}" } ?: trophy?.let { "a:${it.id}" } ?: copy?.let { "r:${it.id}" } ?: shelf?.let { "s:${it.id}" }

    val book: FriendBook? get() = log?.book ?: copy?.book

    /** "your progress in Dune", "your review of Dune", "your Doorstopper stamp", "your shelf Cozy" */
    val subject: String get() {
        if (trophy != null) return "your ${Achievements.name(trophy.key)} stamp"
        if (shelf != null) return "your shelf ${shelf.name}"
        val title = book?.title ?: return "your reading"
        if (log != null) return if (log.percent >= 100) "your finish of $title" else "your progress in $title"
        return "your ${copy?.part?.key} of $title"
    }
}

object Cheers {
    /** One for each kind, also those nobody gave. */
    fun tally(rows: List<GivenCheer>, me: String?): List<CheerCount> = Cheer.entries.map { cheer ->
        val these = rows.filter { it.emoji == cheer.key }
        CheerCount(cheer, these.size, me != null && these.any { it.from == me })
    }

    /** What was given for one thing: the last cheer, who gave any, the last first, and which kinds. */
    data class Group(val key: String, val latest: ReceivedCheer, val people: List<Person>, val cheers: List<Cheer>) {
        val names: String get() = names(people.map { Words.firstName(it.displayName) })

        /** "at 75%", where you were when they cheered. */
        val place: String? get() = latest.log?.takeIf { it.book != null }?.let { place(it.percent) }
    }

    /** One for each thing that was cheered, the last first. */
    fun group(received: List<ReceivedCheer>): List<Group> =
        received.filter { it.key != null }.sortedByDescending { Days.instant(it.at) }.groupBy { it.key.orEmpty() }.map { (key, these) ->
            Group(key, these.first(), these.map { it.from }.distinctBy { it.id }, Cheer.entries.filter { kind -> these.any { it.cheer == kind } })
        }

    /** Null for a finish, which says it already. */
    fun place(percent: Double): String? = if (percent >= 100) null else "at ${Percent.text(percent)}"

    /** "Gavin, Ana and 2 others" */
    fun names(names: List<String>): String = Words.listedShort(names, "others")

    /** A line of Home's: everybody who cheered what reads the same, and the newest one's kind. */
    data class Line(val cheer: Cheer, val names: String, val subject: String)

    fun lines(received: List<ReceivedCheer>): List<Line> = received.groupBy { it.subject }.map { (subject, these) ->
        Line(these.first().cheer, Words.listed(these.map { Words.firstName(it.from.displayName) }.distinct()), subject)
    }
}
