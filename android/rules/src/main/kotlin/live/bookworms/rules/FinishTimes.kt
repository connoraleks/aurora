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

    /** After the name of somebody still reading: "is on day 4, at 71%". */
    fun reading(day: Int?, percent: Double?): String = "is on day ${day ?: 1}, at ${Percent.text(percent ?: 0.0)}"
}
