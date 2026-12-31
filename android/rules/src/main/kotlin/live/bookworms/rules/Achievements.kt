package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** What a stamp is made of. One that's still to earn is [Locked]. */
enum class StampTone { Locked, Bronze, Silver, Gold, Aurora }

/** The kinds of achievements, in the order they stand. */
enum class TrophyKind(val key: String, val title: String) {
    Milestones("milestones", "Milestones"),
    Range("range", "Range"),
    Social("social", "Friends and clubs"),
    Competition("competition", "Competition"),
    Hidden("hidden", "Surprises"),
}

/**
 * An achievement and how far somebody has come with it, as the database has it (describe in
 * src/domain/achievements.ts). [levels] are those they reached, or the years of a [yearly] one.
 */
@Serializable
data class Trophy(
    val key: String, val category: String, val thresholds: List<Int>, val yearly: Boolean = false, val value: Double = 0.0,
    val levels: List<Int> = emptyList(), @SerialName("earned_at") val earnedAt: String? = null, val pinned: Boolean = false,
) {
    /** What the next level takes: [value] of [target] so far. */
    data class Next(val goal: String, val value: Double, val target: Int, val fraction: Double)

    val name: String get() = Achievements.name(key)
    val kind: TrophyKind get() = TrophyKind.entries.find { it.key == category } ?: TrophyKind.Milestones
    val levelCount: Int get() = if (yearly) 1 else thresholds.size

    /** The highest one reached, or how many years. */
    val level: Int get() = if (yearly) levels.size else levels.lastOrNull() ?: 0
    val earned: Boolean get() = level > 0
    val tone: StampTone get() = Achievements.tone(if (yearly) level.coerceAtMost(1) else level, levelCount)

    /** Null once every level is reached. */
    val next: Next? get() {
        val target = (if (yearly) 1.takeIf { !earned } else thresholds.getOrNull(level)) ?: return null
        return Next(Achievements.goal(key, target), minOf(value, target.toDouble()), target, (value / target).coerceIn(0.0, 1.0))
    }

    /** What it took, and for a [yearly] one in which years. */
    val earnedText: String? get() = when {
        !earned -> null
        yearly -> "${Achievements.goal(key, 1)}: ${levels.joinToString(", ")}"
        else -> thresholds.getOrNull(level - 1)?.let { Achievements.goal(key, it) }
    }

    /** What's called almost there: "Bookworm, Level 3" once you have the second. */
    val nextName: String get() = Achievements.title(key, level + 1, levelCount, false)
}

/** One that was just earned, or one [backfilled] for what was read before there were any. */
data class Unlock(val key: String, val level: Int, val levelCount: Int, val yearly: Boolean, val threshold: Int, val backfilled: Boolean = false) {
    val id: String get() = "$key-$level"
    val title: String get() = Achievements.title(key, level, levelCount, yearly)
    val text: String get() = Achievements.goal(key, threshold)
    val tone: StampTone get() = Achievements.tone(if (yearly) 1 else level, if (yearly) 1 else levelCount)

    companion object {
        /** With what the database has of the achievement, if it's there: what each level takes, and whether it's a [yearly] one. */
        fun of(key: String, level: Int, backfilled: Boolean, thresholds: List<Int>?, yearly: Boolean) =
            Unlock(key, level, thresholds?.size ?: 1, yearly, if (yearly) 1 else thresholds?.getOrNull(level - 1) ?: 1, backfilled)
    }
}

/** What achievements are called and take. The database awards them. */
object Achievements {
    /** So many can stand in front. */
    const val FRONT = 3

    private class Copy(val name: String, val goal: (Int) -> String)

    private fun one(name: String, goal: String) = Copy(name) { goal }
    private fun some(name: String, goal: (Int) -> String) = Copy(name, goal)
    private val Int.told get() = Words.formatCount(this)
    private fun Int.of(what: String) = Words.counted(this, what)

    private val all = mapOf(
        "beginnings" to one("Beginnings", "Start your first book"),
        "bookworm" to some("Bookworm") { if (it == 1) "Finish your first book" else "Finish ${it.of("book")}" },
        "page_turner" to some("Page turner") { "Read ${it.told} pages, in any format" },
        "on_a_roll" to some("On a roll") { "Read ${it.told} days in a row" },
        "ring_closer" to some("Ring closer") { "Close your daily ring on ${it.of("day")}" },
        "regular" to some("Regular") { "Read on 5 days a week, ${it.of("week")}" },
        "goal_getter" to one("Goal getter", "Reach your yearly reading goal"),
        "overachiever" to one("Overachiever", "Beat your yearly goal by half again"),
        "every_which_way" to one("Every which way", "Finish a book on paper, as an ebook and as an audiobook"),
        "read_and_listen" to one("Read and listen", "Read and listen to the same book"),
        "doorstopper" to one("Doorstopper", "Finish a book of 600 pages or more"),
        "quick_read" to one("Quick read", "Finish a book under 150 pages"),
        "time_traveller" to one("Time traveler", "Finish a book first published before 1900"),
        "series_finisher" to one("Series finisher", "Finish every book in a series"),
        "back_for_more" to one("Back for more", "Read a book again, start to finish"),
        "explorer" to some("Explorer") { "Finish books in ${it.told} different genres" },
        "critic" to some("Critic") { if (it == 1) "Write your first review" else "Write ${it.of("review")}" },
        "cheerleader" to some("Cheerleader") { "Cheer your friends on ${it.of("time")}" },
        "crowd_favourite" to some("Crowd favorite") { "Get ${it.of("cheer")} from friends" },
        "ready_for_book_club" to one("Ready for book club", "Finish the club read before the meeting"),
        "perfect_attendance" to some("Perfect attendance") { "Say you're going and finish the club read for ${it.of("meeting")}" },
        "conversation_starter" to some("Conversation starter") { "Start ${it.of("discussion")} that get a reply" },
        "matchmaker" to one("Matchmaker", "A book from your club's wishlist overlap wins the vote"),
        "kingmaker" to one("Kingmaker", "Nominate the book that wins a club vote"),
        "recruiter" to one("Recruiter", "Invite someone who joins your club and shelves a book"),
        "buddy_read" to one("Buddy read", "Finish a book within a week of a friend"),
        "founding_member" to one("Founding member", "Join a club in its first month and stay a year"),
        "pace_setter" to one("Pace setter", "Be furthest along in the club read when the meeting starts"),
        "photo_finish" to one("Photo finish", "Finish a club read within an hour of another member"),
        "league_champion" to some("League champion") { if (it == 1) "Finish a week on top of your friend league" else "Top your friend league for ${it.of("week")}" },
        "duelist" to some("Duelist") { if (it == 1) "Win a duel" else "Win ${it.of("duel")}" },
        "good_sport" to one("Good sport", "Lose 5 duels and challenge someone again"),
        "quest_party" to some("Quest party") { if (it == 1) "Help your club complete a quest" else "Help your club complete ${it.of("quest")}" },
        "night_owl" to one("Night owl", "Read between midnight and 4 am"),
        "early_bird" to one("Early bird", "Read between 4 and 6 am"),
        "weekend_binge" to some("Weekend binge") { "Read ${it.told} pages over one weekend" },
        "comeback" to one("Comeback", "Pick reading back up after a month away"),
        "know_when_to_fold" to one("Know when to fold", "Put down a book that wasn't for you"),
        "new_year" to one("New year, new shelf", "Read on the first day of the year"),
    )

    /** Those this version knows. */
    val keys: Set<String> get() = all.keys

    fun name(key: String): String = all[key]?.name ?: key

    /** What reaching [threshold] takes. */
    fun goal(key: String, threshold: Int): String = all[key]?.goal?.invoke(threshold).orEmpty()

    /** The last level is the aurora's, and what there's only one of is gold. */
    fun tone(level: Int, of: Int): StampTone = when {
        level <= 0 -> StampTone.Locked
        of <= 1 -> StampTone.Gold
        level >= of -> StampTone.Aurora
        else -> listOf(StampTone.Bronze, StampTone.Silver, StampTone.Gold)[minOf(2, (level - 1) * 3 / (of - 1))]
    }

    /** "Bookworm", "Bookworm, Level 2" or "Goal getter 2026" */
    fun title(key: String, level: Int, levelCount: Int, yearly: Boolean): String = when {
        yearly -> "${name(key)} $level"
        levelCount > 1 && level > 1 -> "${name(key)}, Level $level"
        else -> name(key)
    }

    /** Of somebody else only what they earned. */
    fun shown(all: List<Trophy>, yours: Boolean): List<Trophy> = if (yours) all else all.filter { it.earned }

    /** Up to [count] that stand in front: those pinned, then the newest, then the highest. */
    fun front(all: List<Trophy>, count: Int = FRONT): List<Trophy> =
        all.filter { it.earned }.sortedWith(compareByDescending(Trophy::pinned).thenByDescending { it.earnedAt.orEmpty() }.thenByDescending { it.tone }).take(count)

    /** The one that's closest to its next level, once it's at [least] so far along. A surprise stays one. */
    fun nearest(all: List<Trophy>, least: Double = 0.5): Trophy? =
        all.filter { it.kind != TrophyKind.Hidden && (it.next?.fraction ?: 0.0).let { along -> along >= least && along < 1 } }.maxByOrNull { it.next?.fraction ?: 0.0 }
}
