package live.bookworms.rules

import java.security.MessageDigest
import java.time.Duration
import java.time.Instant
import kotlin.math.abs
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray

/*
 * Anonymous usage stats (src/domain/usage-stats.ts, UsageStats.swift): what may be counted, in words
 * from fixed lists. A signal can only be made here, so nothing somebody typed can be in one.
 */

enum class UsageEvent(val word: String) {
    ScreenViewed("Screen.viewed"), OnboardingFinished("Onboarding.finished"), BookAdded("Book.added"), ProgressLogged("Progress.logged"), ReaderOpened("Reader.opened"), ClubJoined("Club.joined"),
    DiscussionPosted("Discussion.posted"), FriendRequested("Friend.requested"), StoreOpened("Store.opened"), SearchNoResults("Search.noResults"), ErrorShown("Error.shown"), FeedbackSent("Feedback.sent"),
}

/** Every page there is, on the website and in both apps. */
enum class Screen(val word: String) {
    Landing("Landing"), SignIn("Sign in"), Welcome("Welcome"), JoinAClub("Join a club"), Home("Home"), Library("Library"), FindABook("Find a book"), Search("Search"),
    Author("Author"), Series("Series"), Book("Book"), GiveABook("Give a book"), Discover("Discover"), Awards("Awards"), HelpMePick("Help me pick"), Import("Import"),
    Stats("Stats"), ReadingHistory("Reading history"), BooksInNumbers("Books in numbers"), Goals("Goals"), Clubs("Clubs"), Club("Club"),
    ClubDiscussion("Club discussion"), ClubMeetings("Club meetings"), ClubVote("Club vote"), ClubPolls("Club polls"), ClubSettings("Club settings"),
    ClubWishlists("Club wishlists"), ClubLibrary("Club library"), ClubGoal("Club goal"), ClubBooks("Club books"), ClubMembers("Club members"), Friends("Friends"),
    League("League"), LendingShelf("Lending shelf"), BuddyRead("Buddy read"), Review("Review"), Shelf("Shelf"), Messages("Messages"), Chat("Chat"), People("People"),
    Profile("Profile"), Trophies("Trophies"), CustomizePage("Customize page"), MakeItYours("Make it yours"), Widgets("Widgets"), Notifications("Notifications"),
    Settings("Settings"), SendFeedback("Send feedback"), Acknowledgements("Acknowledgements"), WhatsNew("What's new"), ReportsInbox("Reports inbox"), Reader("Reader"),
    StorySoFar("Story so far"), BookPlaces("Book places"), Other("Other"),
}

/** Where a book was added from. */
enum class BookVia(val word: String) {
    Search("search"), BookPage("book page"), Discover("discover"), Club("club"), Series("series"), File("file"), Other("other");

    companion object {
        /** The only books to add on Home are suggestions. */
        fun from(screen: Screen) = when (screen) {
            Screen.Search, Screen.FindABook, Screen.Author -> Search
            Screen.Book -> BookPage
            Screen.Discover, Screen.Awards, Screen.HelpMePick, Screen.Home -> Discover
            Screen.Series -> Series
            else -> Other
        }
    }
}

/** How somebody said where they are. */
enum class ProgressMode(val word: String) {
    Page("page"), Percent("percent"), Chapter("chapter"), Time("time"), Left("left"), Finished("finished");

    companion object {
        fun of(mode: LogMode) = when (mode) {
            LogMode.Percent -> Percent
            LogMode.Page -> Page
            LogMode.TimeLeft -> Left
            LogMode.Listened -> Time
            LogMode.Chapter -> Chapter
        }
    }
}

/** Where they said it. */
enum class ProgressVia(val word: String) {
    Home("home"), BookPage("book page"), Club("club"), Screenshot("screenshot"), Shortcut("shortcut"), Timer("timer"), Other("other");

    companion object {
        fun from(screen: Screen) = when (screen) {
            Screen.Home -> Home
            Screen.Book -> BookPage
            else -> Other
        }
    }
}

/** How somebody came to a club. */
enum class ClubVia(val word: String) { InviteLink("invite link"), InAppInvite("in-app invite"), Created("created") }

/** What somebody said in a club's discussion. A reaction is an emoji on a passage. */
enum class DiscussionKind(val word: String) { Comment("comment"), Reply("reply"), Reaction("reaction") }

enum class SearchKind(val word: String) { Book("book"), Comic("comic"), People("people") }

/** One thing that happened. */
class Signal private constructor(val type: UsageEvent, val details: Map<String, String> = emptyMap()) {
    companion object {
        val Onboarded = Signal(UsageEvent.OnboardingFinished)
        val FeedbackSent = Signal(UsageEvent.FeedbackSent)

        /** You asked somebody to be friends. Who, is never sent. */
        val FriendRequested = Signal(UsageEvent.FriendRequested)

        fun viewed(screen: Screen) = Signal(UsageEvent.ScreenViewed, mapOf("Screen.name" to screen.word))

        /** An error was shown on [screen]. What it said is never sent. */
        fun errorShown(screen: Screen) = Signal(UsageEvent.ErrorShown, mapOf("Screen.name" to screen.word))

        /** A book that's new in the library: not one that moved, and not an import. */
        fun bookAdded(status: String, via: BookVia, comic: Boolean) =
            if (status in Usage.STATUSES) Signal(UsageEvent.BookAdded, mapOf("Book.status" to status, "Book.via" to via.word, "Book.kind" to if (comic) "comic" else "book")) else null

        fun progressLogged(format: String, mode: ProgressMode, via: ProgressVia, finished: Boolean) = Format.of(format)?.let {
            Signal(UsageEvent.ProgressLogged, mapOf("Progress.format" to it.key, "Progress.mode" to mode.word, "Progress.via" to via.word, "Progress.finished" to "$finished"))
        }

        /** You're in a club that's new to you. Which one is never sent. */
        fun clubJoined(via: ClubVia) = Signal(UsageEvent.ClubJoined, mapOf("Club.via" to via.word))

        /** Nothing of what was said, or where. */
        fun discussionPosted(kind: DiscussionKind) = Signal(UsageEvent.DiscussionPosted, mapOf("Discussion.kind" to kind.word))

        /** A place to have a book was opened, by the [id] its link has in Get a copy. */
        fun storeOpened(id: String) = Signal(UsageEvent.StoreOpened, mapOf("Store.name" to if (id in Usage.STORES) id else "other"))

        /** A search that found nothing. The words are never sent. */
        fun searchNoResults(kind: SearchKind) = Signal(UsageEvent.SearchNoResults, mapOf("Search.kind" to kind.word))
    }
}

object Usage {
    const val APP = "7E263679-739B-4B85-B3D4-3ADC5F8C6D26"
    const val URL = "https://nom.telemetrydeck.com/v2/namespace/com.bookworms/"
    const val SALT = "bookworms-usage-v1"

    /** The hashes of accounts that never count: the one the app stores' reviewers use. */
    val EXCLUDED = setOf("c91e9fe6633e970cd50fceed29ef0fd8e5f0f795611d23a6283a7ccd26af65a4")

    val STATUSES = listOf("want_to_read", "reading", "finished", "did_not_finish")
    val STORES = listOf("standard_ebooks", "gutenberg", "librivox", "libby", "hoopla", "bookshop", "kobo", "ebooks_com", "libro_fm", "kindle", "audible", "apple_books", "other")

    /** Stands in for an account, and doesn't lead back to it. */
    fun hash(userId: String): String =
        MessageDigest.getInstance("SHA-256").digest("$SALT:${userId.lowercase()}".encodeToByteArray()).joinToString("") { "%02x".format(it) }

    /** The day itself is never sent. */
    fun accountAge(madeAt: Instant?, now: Instant): String {
        val days = Duration.between(madeAt ?: return "older", now).toHours() / 24.0
        return when {
            days < 1 -> "first day"
            days < 7 -> "first week"
            days < 30 -> "first month"
            else -> "older"
        }
    }

    /** Whether [screen] is still to be counted today, and what to remember of it: each counts once a day for each person. */
    fun countOnce(stored: String?, screen: Screen, day: String, who: String): Pair<Boolean, String> {
        val before = runCatching { Json.parseToJsonElement(stored.orEmpty()) as JsonObject }.getOrNull()
        fun word(name: String) = (before?.get(name) as? JsonPrimitive)?.contentOrNull
        val seen = if (word("d") == day && word("u") == who) before?.get("s")?.jsonArray.orEmpty().mapNotNull { (it as? JsonPrimitive)?.takeIf(JsonPrimitive::isString)?.content } else emptyList()
        val isNew = screen.word !in seen
        val next = buildJsonObject {
            put("d", day)
            put("u", who)
            putJsonArray("s") { (if (isNew) seen + screen.word else seen).forEach(::add) }
        }
        return isNew to next.toString()
    }

    /** iOS's names for text sizes, and how much larger than usual each is. */
    private val SIZES = mapOf(
        "XS" to 0.82, "S" to 0.88, "M" to 0.94, "L" to 1.0, "XL" to 1.12, "XXL" to 1.24, "XXXL" to 1.35, "AccessibilityM" to 1.65, "AccessibilityL" to 1.94,
        "AccessibilityXL" to 2.35, "AccessibilityXXL" to 2.76, "AccessibilityXXXL" to 3.12,
    )

    /** The nearest of the iPhone's, so both apps land in one chart. */
    fun textSize(scale: Float): String = SIZES.minBy { abs(it.value - scale) }.key

    fun theme(key: String?): String = key?.takeIf { it == "night" || it == "paper" } ?: "system"

    /** This copy of the app and the phone it's on. */
    data class Facts(val version: String, val build: String, val model: String, val system: String)

    /** Somebody's hash, and a made-up word for the time the app has been open. */
    data class Who(val hash: String, val visit: String, val madeAt: Instant?)

    /** What the app looks like as it's counted. */
    data class Now(val layout: String, val theme: String, val textSize: String)

    fun message(signal: Signal, who: Who, facts: Facts, looks: Now, test: Boolean, now: Instant): String = buildJsonObject {
        put("appID", APP)
        put("clientUser", who.hash)
        put("sessionID", who.visit)
        put("type", signal.type.word)
        put("isTestMode", test)
        put("payload", JsonObject((mapOf(
            "BookWorms.platform" to "android", "BookWorms.channel" to "google play", "BookWorms.layout" to looks.layout, "BookWorms.theme" to looks.theme, "BookWorms.accountAge" to accountAge(who.madeAt, now),
            "TelemetryDeck.Device.modelName" to facts.model, "TelemetryDeck.Device.systemVersion" to facts.system,
            "TelemetryDeck.AppInfo.version" to facts.version, "TelemetryDeck.AppInfo.buildNumber" to facts.build, "TelemetryDeck.Accessibility.preferredContentSizeCategory" to looks.textSize,
        ) + signal.details).mapValues { JsonPrimitive(it.value) }))
    }.toString()

    /** Several [messages] in one request. */
    fun batch(messages: List<String>): String = buildJsonArray { messages.forEach { add(Json.parseToJsonElement(it)) } }.toString()
}
