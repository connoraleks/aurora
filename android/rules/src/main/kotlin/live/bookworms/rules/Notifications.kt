package live.bookworms.rules

import java.time.DateTimeException
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** What it says, and the website's way to what it's about. */
data class NewsText(val title: String, val body: String?, val href: String)

/**
 * Something new for you, as the database keeps it: who, what and where, in parts
 * (src/domain/notifications.ts). Several of a kind can be one, which [updatedAt] then says the last of.
 */
@Serializable
data class Notification(
    val id: String, val kind: String, @SerialName("club_id") val clubId: String?, @SerialName("subject_id") val subjectId: String?, val data: JsonElement? = null,
    @SerialName("created_at") val createdAt: String, @SerialName("updated_at") val updatedAt: String, @SerialName("read_at") val readAt: String?,
) {
    val isUnread: Boolean get() = readAt == null
    val isCheer: Boolean get() = kind == "cheer"

    /** Whether any of these people is in it, also as one of several. */
    fun isFrom(people: Set<String>): Boolean = (data.parts?.get("actor_ids").items.map { it.text } + data.parts?.get("reviewer_id").text + data.parts?.get("owner_id").text).any { it in people }

    /** What others wrote about a club's book, which its discussion shows. */
    internal val isTalk: Boolean get() = kind == "reply" || kind == "discussion"
    internal val isFriends: Boolean get() = kind in FRIENDS

    /** "now", "5m", "2h", "3d", "4w" */
    fun age(now: Instant): String = aged(now) { n, unit -> "$n${unit.first()}" }

    /** The same in words: "now", "5 minutes ago" */
    fun ago(now: Instant): String = aged(now) { n, unit -> "${Words.counted(n.toInt(), unit)} ago" }

    private fun aged(now: Instant, say: (Long, String) -> String): String {
        val ago = MeetingTimes.moment(updatedAt)?.let { Duration.between(it, now) } ?: return "now"
        return when {
            ago.toMinutes() < 1 -> "now"
            ago.toHours() < 1 -> say(ago.toMinutes(), "minute")
            ago.toDays() < 1 -> say(ago.toHours(), "hour")
            ago.toDays() < 7 -> say(ago.toDays(), "day")
            else -> say(ago.toDays() / 7, "week")
        }
    }

    /** Where it leads, or null to stay where you are. A book somebody recommends waits among what's for you, where you can add it. */
    val place: AppPlace? get() = if (kind == "recommendation") AppPlace.Friends else AppPlace.of(text(ZoneId.of("UTC"), filter = true).href)

    /** In your [zone]. [filter]: swear words in what others wrote are covered. */
    fun text(zone: ZoneId, filter: Boolean): NewsText = NewsWords(this, zone, filter).text()

    companion object {
        /** What the list asks for, which is also all that the phone keeps. */
        const val MOST = 60

        private val FRIENDS = setOf("friend_request", "friend_accepted", "duel_challenge", "duel_accepted", "duel_result")

        /** Messages wait in Social, never in this list. */
        fun isMessage(kind: String): Boolean = kind == "message" || kind == "club_message" || kind == "message_reply"

        /** What Home lists: what's unread, without cheers while it has those in a line of their own ([skipCheers]). */
        fun forYou(all: List<Notification>, skipCheers: Boolean): List<Notification> = all.filter { it.isUnread && !(skipCheers && it.isCheer) }
    }
}

/** A page that shows what some news is about, so that you needn't read it in the list as well (public.mark_notifications_read_for). */
sealed interface Seen {
    fun has(news: Notification): Boolean

    /** Everything about it but what's said of its books. */
    data class Club(val id: String) : Seen {
        override fun has(news: Notification) = news.clubId == id && !news.isTalk
    }

    data class Discussion(val clubBookId: String) : Seen {
        override fun has(news: Notification) = news.isTalk && news.data.parts?.get("club_book_id").text == clubBookId
    }

    /** Who wants to be your friend, and duels. */
    data object Friends : Seen {
        override fun has(news: Notification) = news.isFriends
    }
}

/** How much is new, as the database counts it: in the bell's list, from friends, in each of your [clubs], and of your chats. */
data class Badges(val unread: Int = 0, val friends: Int = 0, val clubs: Map<String, Int> = emptyMap(), val messages: Int = 0) {
    val inClubs: Int get() = clubs.values.sum()

    /** What the Social tab says. */
    val social: Int get() = inClubs + friends

    /** Without these, of which only what's unread was counted. */
    fun without(read: Collection<Notification>): Badges = read.filter { it.isUnread }.let { those ->
        Badges((unread - those.size).coerceAtLeast(0), (friends - those.count { it.isFriends }).coerceAtLeast(0), clubs.mapValues { (club, count) -> count - those.count { it.clubId == club } }.filterValues { it > 0 }, messages)
    }

    /** By how much there's more than [before], or null when there isn't. */
    fun over(before: Badges): Badges? = Badges((unread - before.unread).coerceAtLeast(0), (friends - before.friends).coerceAtLeast(0), clubs.mapValues { (club, count) -> count - (before.clubs[club] ?: 0) }.filterValues { it > 0 }, (messages - before.messages).coerceAtLeast(0)).takeIf { it != Badges() }

    companion object {
        fun of(json: JsonElement?): Badges {
            fun count(one: JsonElement?) = one.number?.toInt()?.coerceAtLeast(0) ?: 0
            return json.parts.let { all -> Badges(count(all?.get("unread")), count(all?.get("friends")), all?.get("clubs").parts.orEmpty().mapValues { count(it.value) }.filterValues { it > 0 }, count(all?.get("messages"))) }
        }
    }
}

private class NewsWords(private val news: Notification, private val zone: ZoneId, private val filter: Boolean) {
    private val data: JsonObject = news.data.parts ?: JsonObject(emptyMap())
    private fun said(name: String) = data[name].text
    private fun any(name: String) = data[name].filled
    private fun whole(name: String) = data[name].number?.toInt()
    private fun shown(words: String) = WordFilter.shown(words, filter)

    private val actor = said("actor_name") ?: "Someone"
    private val club = said("club_name") ?: "your club"
    private val book = said("book_title") ?: "the book"
    private val count = whole("count") ?: 1
    private val snippet = any("snippet")?.let(::shown)
    private val shelf = any("shelf_name")?.let(::shown) ?: "a shelf"
    private val people = data["actor_ids"].items.size.coerceAtLeast(1)

    /** "Ana and 2 others" */
    private val names = if (people <= 1) actor else "$actor and ${if (people == 2) "1 other" else "${people - 1} others"}"

    private val clubPath = news.clubId?.let { "/clubs/$it" } ?: "/clubs"
    private val discussionPath = any("club_book_id")?.let { "$clubPath/books/$it" } ?: clubPath
    private val commentPath = any("comment_id")?.let { "$discussionPath#comment-$it" } ?: discussionPath
    private val reviewPath = any("user_book_id")?.let { "/reviews/$it" } ?: CHEERS
    private val shelfPath = any("collection_id")?.let { "/shelves/$it" } ?: CHEERS
    private val buddyPath = news.subjectId?.let { "/buddy-reads/$it" } ?: "/friends"
    private val libraryPath = any("book_id")?.takeIf { news.clubId != null }?.let { "$clubPath/library?book=$it" } ?: clubPath
    private fun bookPath(part: String, without: String) = any("book_id")?.let { "/books/$it$part" } ?: without
    private val lendPath = bookPath("#lend", "/shelf?shelf=lending")
    private val borrowPath = bookPath("", "/friends/lending")

    private fun day(name: String, pattern: String = "MMMM d"): String? = any(name)?.let {
        try {
            Days.text(it, pattern)
        } catch (_: DateTimeException) {
            null
        }
    }

    private fun quoted(words: String?) = words?.let { "“$it”" }
    private val onlyOne = snippet.takeIf { count <= 1 }

    fun text(): NewsText = when (news.kind) {
        "friend_request" -> NewsText("$actor sent you a friend request", null, "/friends")
        "friend_accepted" -> NewsText("$actor accepted your friend request", null, any("username")?.let { "/people/$it" } ?: "/friends")
        "message", "club_message", "message_reply" -> message()
        "guestbook" -> NewsText(if (people <= 1 && count > 1) "$actor left $count notes in your guestbook" else "$names signed your guestbook", onlyOne, any("profile_username")?.let { "/people/$it#guestbook" } ?: "/home")
        "recommendation" -> NewsText("$actor thinks you'd like $book", snippet, bookPath("#friends", "/friends"))
        "recommendation_added" -> NewsText("$actor added $book to their library", "You recommended it.", bookPath("", "/friends"))
        "spot_note" -> NewsText("$actor left you a note in $book", spot()?.let { "It opens when you reach $it%." } ?: "It opens when you get there.", bookPath("#friends", "/friends"))
        "spot_note_reached" -> NewsText("You reached $actor's note in $book", snippet, bookPath("#friends", "/friends"))
        "buddy_invite" -> NewsText("$actor invited you to buddy read $book", "Join to see each other's progress.", buddyPath)
        "buddy_joined" -> NewsText("$names joined your buddy read of $book", null, buddyPath)
        "buddy_week" -> week()
        "finish_behind" -> behind()
        "loan_request" -> NewsText("$actor would like to borrow $book", quoted(snippet) ?: "Say yes when you're ready to hand it over.", lendPath)
        "loan_lent" -> NewsText("$actor is lending you $book", day("due_on")?.let { "It goes back by $it." } ?: "There's no return date.", borrowPath)
        "loan_asked_back" -> NewsText("$actor would like $book back", quoted(snippet) ?: "Give it back when you next see each other.", borrowPath)
        "loan_due" -> NewsText("$book goes back to $actor soon", day("due_on")?.let { "By $it. Still reading? You can keep it two more weeks." }, borrowPath)
        "loan_past_due" -> NewsText("$actor still has $book", day("due_on")?.let { "It was due back $it." }, lendPath)
        "loan_more_time" -> NewsText("$actor is keeping $book a little longer", day("due_on")?.let { "Now due back $it. You can still ask for it back." }, lendPath)
        "loan_returned" -> NewsText("$actor gave $book back", any("next_name")?.let { "$it is next on the waitlist." }, lendPath)
        "file_request" -> NewsText("$actor asks to borrow $book for $days", "To read offline. You may not be able to open it until they're done.", libraryPath)
        "file_lent" -> NewsText("$actor lent you $book for $days", "Save it in the iPhone app to read offline.", libraryPath)
        "file_asked_back" -> NewsText("$actor would like $book back", "It leaves your phone the next time you open Book Worms.", libraryPath)
        "club_invite" -> NewsText("$actor invited you to join $club", "Accept or decline in Social.", "/clubs")
        "club_owner" -> NewsText(any("actor_name")?.let { "$it made you the owner of $club" } ?: "You're now the owner of $club", "You can choose its admins and change anything in Club settings.", clubPath)
        "reply" -> NewsText("$actor replied to you about $book", snippet, commentPath)
        "discussion" -> NewsText(if (people == 1 && count > 1) "$actor posted $count times about $book" else "${if (count <= 1) actor else names} posted about $book", snippet?.let { "$club: $it" } ?: club, if (count <= 1) commentPath else discussionPath)
        "meeting_new", "meeting_changed", "meeting_reminder", "meeting_cancelled" -> meeting()
        "round_nominating" -> nominating()
        "round_voting" -> NewsText("Voting is open in $club", said("round_title"), "$clubPath/vote")
        "nomination_removed" -> NewsText("$actor removed $book from the vote in $club", if (said("round_status") == "nominating") "You can nominate another book." else said("round_title"), "$clubPath/vote")
        "poll" -> NewsText("$actor started a poll in $club", any("question")?.let(::shown), "$clubPath/polls")
        "club_read" -> NewsText(
            if (data["from_vote"].yes) "$book won the vote in $club" else if (said("status") == "current") "$club is now reading $book" else "$club added $book to its reading list",
            day("finish_by")?.takeIf { said("status") == "current" }?.let { "Finish by $it" }, discussionPath,
        )
        "member_joined" -> NewsText("$names joined $club", null, any("username")?.takeIf { people <= 1 }?.let { "/people/$it" } ?: clubPath)
        "review_reply" -> NewsText(replied("replied to your $made", "replied on their $made", "${said("reviewer_name") ?: "a friend"}'s $made", "reviewer_id", "to"), onlyOne, reviewPath)
        "shelf_reply" -> NewsText(replied("replied on your shelf $shelf", "replied on their shelf $shelf", "${said("owner_name") ?: "a friend"}'s shelf $shelf", "owner_id", "on"), onlyOne, if (shelfPath == CHEERS) CHEERS else "$shelfPath#replies")
        "shelf_suggestion" -> NewsText(
            "$names suggested ${if (people > 1) "books" else if (count <= 1) "a book" else "$count books"} for your shelf $shelf",
            any("book_title")?.takeIf { count <= 1 }?.let { listOfNotNull(it, snippet).joinToString(". ") }, if (shelfPath == CHEERS) CHEERS else "$shelfPath#suggestions",
        )
        "shelf_suggestion_added" -> NewsText("$actor added your suggestion to $shelf", any("book_title")?.let { title -> whole("number")?.takeIf { it != 0 }?.let { "$title is number $it." } ?: "$title is on the shelf now." }, shelfPath)
        "shelf_copied" -> NewsText("$names saved a copy of your shelf $shelf", null, shelfPath)
        "friend_review" -> if (count <= 1) NewsText("$actor reviewed $book", null, reviewPath) else NewsText("$actor reviewed $count books", null, CHEERS)
        "cheer" -> cheer()
        "duel_challenge" -> NewsText("$actor challenged you to a duel", "$duel. Accept or decline in Social.", LEAGUE)
        "duel_accepted" -> NewsText("$actor accepted your duel", "$duel. It starts now.", LEAGUE)
        "duel_result" -> when (said("result")) {
            "won" -> NewsText("You won your duel with $actor", null, LEAGUE)
            "draw" -> NewsText("Your duel with $actor ended in a draw", null, LEAGUE)
            "lost" -> NewsText("Your duel with $actor is over", "$actor took this one. Rematch?", LEAGUE)
            else -> NewsText("Your duel with $actor is over", null, LEAGUE)
        }
        "club_quest" -> NewsText("$club completed a quest", quest(), clubPath)
        "club_goal" -> goal()
        "report" -> report()
        "feedback" -> feedback()
        else -> NewsText("Something new in Book Worms", null, "/notifications")
    }

    /** What a cheer or a reply is about: a review, a rating, or that a book was finished. */
    private val made get() = "${said("part")?.takeIf { it == "rating" || it == "finish" } ?: "review"} of $book"
    private val days get() = (whole("days") ?: 1).let { if (it == 1) "1 day" else "$it days" }
    private val duel get() = (DuelMetric.of(said("metric") ?: "pages") ?: DuelMetric.Days).title(whole("length_days") ?: 7, said("book_title"))

    /** No words when it's about a book: you may not be that far. */
    private fun message() = NewsText(
        when (news.kind) { "message" -> actor; "message_reply" -> "$actor replied to you in $club"; else -> "$actor in $club" },
        snippet ?: "Sent a message about a book", news.subjectId?.let { "/messages/$it" } ?: "/messages",
    )

    /** The database writes a percent as a number or as its digits. */
    private fun spot(): Int? = (data["percent"] as? JsonPrimitive)?.contentOrNull?.toDoubleOrNull()?.let(Percent::reach)

    private fun week(): NewsText {
        val week = whole("week")?.takeIf { it != 0 }
        val weeks = whole("weeks")?.takeIf { it != 0 }
        val covers = listOfNotNull(any("label"), day("ends_on", "EEE, MMM d")?.let { "by $it" }).joinToString(", ")
        return NewsText("${if (week != null && weeks != null) "Week $week of $weeks" else "A new week"} starts in your buddy read of $book", covers.takeIf(String::isNotEmpty)?.let { "$it." }, buddyPath)
    }

    private fun behind(): NewsText {
        val by = day("finish_by")
        val perDay = whole("per_day")?.takeIf { it != 0 }
        // A book you haven't begun isn't one you're behind in.
        val unbegun = (data["started"] as? JsonPrimitive)?.contentOrNull == "false"
        val unit = said("per_day_unit").let { key -> if (key == "percent") null else PaceUnit.entries.find { it.key == key } ?: PaceUnit.Pages }
        return NewsText(if (unbegun) "Time to start $book" else "You're a little behind in $book", if (perDay != null && by != null) "${FinishPlans.amount(perDay, unit)} a day gets you there by $by." else null, bookPath("#finish", "/goals"))
    }

    private fun meeting(): NewsText {
        val at = any("starts_at")?.let { MeetingTimes.text(it, zone.id) }
        if (news.kind == "meeting_cancelled") return NewsText("${said("title") ?: "A meeting"} was canceled", if (at != null) "$club · was $at" else club, "$clubPath/meetings")
        val name = said("title") ?: "Meeting"
        val title = when (news.kind) { "meeting_new" -> "New meeting in $club: $name"; "meeting_changed" -> "$name has changed"; else -> "Coming up: $name" }
        return NewsText(title, if (at != null) at + any("location")?.let { " · $it" }.orEmpty() else club, "$clubPath/meetings${any("meeting_id")?.let { "/$it" }.orEmpty()}")
    }

    private fun nominating(): NewsText {
        val each = whole("nominations_per_member")?.takeIf { it != 0 }
        return NewsText("Nominations are open${if (data["reopened"].yes) " again" else ""} in $club", "${said("round_title") ?: "Next book"}${each?.let { ": suggest up to $it ${if (it == 1) "book" else "books"}" }.orEmpty()}", "$clubPath/vote")
    }

    /** Whoever it belongs to hears of their own. Somebody else who wrote there hears whose it is. */
    private fun replied(toYou: String, onTheirs: String, whose: String, owner: String, word: String): String = when {
        (data["yours"] as? JsonPrimitive)?.contentOrNull != "false" -> "$names $toYou"
        people <= 1 && data["actor_ids"].items.firstOrNull().text == said(owner) -> "$actor $onTheirs"
        else -> "$names also replied $word $whose"
    }

    private fun cheer(): NewsText {
        val who = any("emoji")?.let { "${Cheer.of(it)?.emoji.orEmpty()} " }.orEmpty() + names
        val stamp = any("achievement_key")
        return when {
            any("user_book_id") != null -> NewsText("$who cheered your $made", null, reviewPath)
            any("collection_id") != null -> NewsText("$who cheered your shelf $shelf", null, shelfPath)
            stamp != null -> NewsText("$who cheered your ${if (stamp in Achievements.keys) Achievements.name(stamp) else "achievement"} stamp", null, CHEERS)
            else -> NewsText("$who cheered your reading", said("book_title"), CHEERS)
        }
    }

    private fun quest(): String = Quest("", pages = (said("quest_kind") ?: "pages") == "pages", month = any("month")?.takeIf { day("month") != null }, bookTitle = said("book_title"), target = whole("target") ?: 0, earned = true).title

    private fun goal(): NewsText {
        val year = whole("year") ?: ClubGoal.year(MeetingTimes.moment(news.updatedAt) ?: Instant.EPOCH)
        val goal = ClubGoal.Goal(ClubGoal.Kind.of(said("goal_kind")) ?: ClubGoal.Kind.Books, whole("target") ?: 0, 0, year).title
        val way = news.clubId?.let { "/clubs/$it/goal${whole("year")?.let { "?year=$it" }.orEmpty()}" } ?: "/goal"
        return if (said("goal_event") == "reached") NewsText("$club reached its $year goal", "$goal. Well read, everyone.", way) else NewsText("$actor set a $year goal for $club", "$goal. Everything you read counts.", way)
    }

    private fun report(): NewsText {
        val type = any("subject_type")
        val about = type?.let { REPORTED[it] ?: "a $it" } ?: "something"
        val reason = any("reason")?.takeIf { count <= 1 }?.let { REASONS[it] ?: it }
        return NewsText(if (count <= 1) "New report about $about" else "$count new reports to review", if (reason != null) "Reason: $reason. Review it within 24 hours." else "Review them within 24 hours.", "/reports")
    }

    private fun feedback(): NewsText {
        val from = when (said("platform")) { "web" -> "website"; "android" -> "Android app"; else -> "iPhone app" }
        val title = if (count > 1) "$count new feedback notes" else if (said("source") == "testflight") "New TestFlight feedback" else "New feedback from the $from"
        return NewsText(title, quoted(any("snippet")?.takeIf { count <= 1 }) ?: "Read them in the inbox.", "/reports#feedback")
    }

    private companion object {
        /** Among what friends do, where the cheers you got are. */
        const val CHEERS = "/friends#activity"
        const val LEAGUE = "/friends/league"
        val REPORTED = mapOf("user" to "a person", "review_reply" to "a reply to a review", "shelf_reply" to "a reply under a shelf", "guestbook" to "a guestbook note", "friend_note" to "a note between friends", "message" to "a message")
        val REASONS = mapOf("spam" to "Spam", "harassment" to "Harassment", "hate" to "Hate speech", "sexual" to "Sexual content", "spoilers" to "Unmarked spoilers", "piracy" to "Piracy", "other" to "Other")
    }
}
