package live.bookworms.rules

import java.time.DateTimeException
import java.time.Instant
import java.time.ZoneId

/** What starting a book asks first. Without a [detail] nothing ends for it. */
data class StartQuestion(val question: String, val detail: String?)

/** A club as far as the card of the book you're in goes by it: what it's on, when it meets next, and how many read along. */
data class ClubOn(val clubId: String, val bookId: String?, val clubBookId: String?, val meetingAt: String?, val readers: Int)

/** The books a club reads, and the day it wants to be done by (src/domain/club-books.ts, club-hub.ts and club-cards.ts). */
object ClubBooks {
    /** Under the question, before its buttons. */
    const val START_TELLS = "Everyone in the club gets a note that it started."
    const val NOT_YET = "Not yet"

    /** So many days from now a day is picked from, when there's none yet or it has passed. */
    const val FINISH_DAYS = 28

    /** From here on it's "200+ finished". */
    private const val MANY = 200

    /** [current] is what the club is on, which ends. */
    fun startQuestion(next: String, current: String?): StartQuestion =
        StartQuestion("Start $next now?", current?.let { "$it moves to the club's finished books. Its discussion stays open, and everyone keeps their own place." })

    /** "Reading since December 19 · 8 days" */
    fun readingSince(startedAt: String?, today: String, zone: ZoneId): String? {
        val day = (moment(startedAt) ?: return null).dayIn(zone)
        val days = Days.daysBetween(day, today)
        if (days <= 0) return "Started today"
        val long = when {
            days < 14 -> Words.counted(days, "day")
            days < 61 -> Words.counted(days / 7, "week")
            days < 365 -> Words.counted((days / 30.4375).toInt(), "month")
            else -> Words.counted((days / 365.25).toInt().coerceAtLeast(1), "year")
        }
        return "Reading since ${FinishPlans.date(day, today)} · $long"
    }

    /** "January 16 · 16 days left" */
    fun finishBy(day: String?, today: String): String = if (day == null) "No date set" else "${FinishPlans.date(day, today)} · ${off(day, today)}"

    /** "by Jan 1 · 5 days left", beside the book's name. */
    fun finishByShort(day: String?, today: String): String? = day?.let { "by ${Days.shortDay(it)} · ${off(it, today)}" }

    private fun off(day: String, today: String): String = Days.daysBetween(today, day).let {
        when {
            it == 0 -> "today"
            it > 0 -> "${Words.counted(it, "day")} left"
            else -> "${Words.counted(-it, "day")} ago"
        }
    }

    /** "Up next: Emma · 3 finished" */
    fun status(upNext: String?, finished: Int): String =
        listOfNotNull(upNext?.let { "Up next: $it" }, if (finished > 0) "${if (finished >= MANY) "$MANY+" else "$finished"} finished" else null).joinToString(" · ").ifEmpty { "Up next and past books" }

    /** How many of its members are done with the book. */
    fun finishedCount(done: Int, members: Int): String = when {
        members <= 1 -> if (done > 0) "You've finished it" else "You haven't finished it yet"
        done <= 0 -> "Nobody has finished it yet"
        done >= members -> "Everyone has finished it"
        else -> "$done of $members ${if (done == 1) "has" else "have"} finished it"
    }

    /** Under the button that starts it. */
    fun waitsUntilStarted(title: String): String = "$title waits in Up next until you start it."

    /** For members, who can't start it: what it's waiting for. [count] is from [finishedCount], or null while nobody knows. */
    fun startsWhen(current: String?, count: String?): String = if (current == null) "An admin starts it when the club is ready." else "An admin starts it when the club is done with $current." + if (count == null) "" else " $count."

    /** The winner of a vote while it waits, and under it what for. One book on its own is chosen, not voted for. */
    fun winnerRow(title: String, nominations: Int, isAdmin: Boolean, current: String?): Pair<String, String> =
        (if (nominations > 1) "$title won the vote" else "$title is next") to (if (isAdmin) "Up next, when you're ready" else if (current != null) "Up next, after $current" else "Up next")

    /** Under the winner once it's read: "Started today. Finish by January 31." */
    fun startedLine(startedAt: String?, finishBy: String?, today: String, zone: ZoneId): String {
        val began = moment(startedAt)?.dayIn(zone)?.let { if (Days.daysBetween(it, today) <= 0) "Started today." else "Started ${FinishPlans.date(it, today)}." }
        return listOfNotNull(began, finishBy?.let { "Finish by ${FinishPlans.date(it, today)}." }).joinToString(" ")
    }

    /** Where a picker starts for a book that's to be finished by [day]. */
    fun firstDay(day: String?, today: String): String = day?.takeIf { it >= today } ?: Days.addDays(today, FINISH_DAYS)

    /** The club to show on the card of a book you're in: one that's on it now. Of several the one that meets first, then the one most read along in. */
    fun reading(bookId: String, clubs: List<ClubOn>): ClubOn? =
        clubs.filter { it.bookId == bookId && it.clubBookId != null }.minWithOrNull(compareBy<ClubOn> { moment(it.meetingAt) ?: Instant.MAX }.thenByDescending { it.readers }.thenBy { it.clubId })

    /** "Your club meets Sun, Jan 10" on that card. Without a meeting or a day it only says which club. */
    fun cardLine(club: String, meetingAt: String?, finishBy: String?, today: String, zone: ZoneId): String {
        val meets = moment(meetingAt)
        return when {
            meets != null -> "Your club meets ${Days.text(meets.dayIn(zone), "EEE, MMM d")}"
            finishBy != null && finishBy >= today -> "Your club finishes by ${Days.shortDay(finishBy)}"
            else -> "With $club"
        }
    }

    private fun Instant.dayIn(zone: ZoneId): String = atZone(zone).toLocalDate().toString()

    private fun moment(at: String?): Instant? = try {
        at?.let(Days::instant)
    } catch (_: DateTimeException) {
        null
    }
}
