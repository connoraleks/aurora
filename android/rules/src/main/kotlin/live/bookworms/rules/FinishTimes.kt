package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Somebody who finished a book, with their [place] and [days], or who's on this [day] of it. A row of finish_times. */
@Serializable
data class FinishTime(
    @SerialName("user_id") val id: String,
    val username: String,
    @SerialName("display_name") val name: String,
    @SerialName("avatar_url") val avatarUrl: String? = null,
    val format: String? = null,
    /** Ties share one. */
    val place: Int? = null,
    val days: Int? = null,
    val day: Int? = null,
    @SerialName("progress_percent") val percent: Double? = null,
) {
    val person get() = Person(id, username, name, avatarUrl)
}

/** In how many days you, your friends and your clubmates read a book (src/domain/finish-times.ts). Who is ranked, the database decides. */
object FinishTimes {
    const val NOTE = "First day to last day, the same for every format."
    const val CLUB_NOTE = "Shown once the club has met. Each person's clock starts on their own first day."

    /** All of them, or none when there's nobody but [me]. */
    fun shown(times: List<FinishTime>, me: String): List<FinishTime> = if (times.all { it.id == me }) emptyList() else times

    fun done(times: List<FinishTime>): List<FinishTime> = times.filter { it.days != null }

    /** Where you are yourself stands at the top of the page. */
    fun stillReading(times: List<FinishTime>, me: String): List<FinishTime> = times.filter { it.days == null && it.id != me }

    /** "9 days". */
    fun days(days: Int): String = Words.counted(days, "day")

    /** Under a name: how they read it. */
    fun format(format: String?): String? = when (Format.of(format)) {
        Format.Physical -> "On paper"
        Format.Ebook -> "Ebook"
        Format.Audiobook -> "Audiobook"
        null -> null
    }

    data class Pace(val text: String, val who: FinishTime)

    /** "Priya finished it in 7 days": the quickest of the others, to read toward. */
    fun pace(times: List<FinishTime>, me: String): Pace? {
        val others = done(times).filter { it.id != me }
        val who = others.minByOrNull { it.days!! } ?: return null
        val days = if (who.days == 1) "a day" else days(who.days!!)
        val name = Words.firstName(who.name)
        return Pace(if (others.size == 1) "$name finished it in $days" else "Quickest so far: $name, in $days", who)
    }

    data class Fastest(val title: String, val detail: String)

    /** A club's heading: "Fastest finish: you", with in how many days. Null with fewer than two to compare. */
    fun fastest(times: List<FinishTime>, me: String): Fastest? {
        val done = done(times)
        val first = done.filter { it.place == 1 }
        if (done.size < 2 || first.isEmpty()) return null
        val names = first.sortedByDescending { it.id == me }.map { if (it.id == me) "you" else Words.firstName(it.name) }
        val how = if (first.size == 1) format(first[0].format)?.lowercase() else null
        return Fastest("Fastest finish: ${if (names.size > 3) "a tie of ${names.size}" else Words.listed(names)}", listOfNotNull(days(first[0].days!!), how).joinToString())
    }

    /** After the name of somebody still reading: "is on day 4, at 71%". */
    fun reading(day: Int?, percent: Double?): String = "is on day ${day ?: 1}, at ${Percent.text(percent ?: 0.0)}"
}
