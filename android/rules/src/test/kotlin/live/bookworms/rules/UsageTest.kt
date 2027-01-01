package live.bookworms.rules

import java.time.Instant
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class UsageTest {
    private val now = Instant.parse("2026-12-31T12:00:00Z")

    @Test fun `has the website's names`() {
        val names = known<List<String>>("usage-names")
        assertEquals(names["events"], UsageEvent.entries.map { it.word })
        assertEquals(names["screens"], Screen.entries.map { it.word })
        assertEquals(names["excluded"], Usage.EXCLUDED.toList())
        assertEquals(known<String>("usage-address"), mapOf("app" to Usage.APP, "url" to Usage.URL, "salt" to Usage.SALT))
    }

    @Test fun `has the website's words for every detail`() {
        val website = known<Map<String, List<String>>>("usage-details").values.fold(emptyMap<String, List<String>>()) { all, one -> all + one }
        val android = mapOf(
            "Screen.name" to Screen.entries.map { it.word }, "Book.status" to Usage.STATUSES, "Book.via" to BookVia.entries.map { it.word }, "Book.kind" to listOf("book", "comic"),
            "Progress.format" to Format.entries.map { it.key }, "Progress.mode" to ProgressMode.entries.map { it.word }, "Progress.via" to ProgressVia.entries.map { it.word },
            "Progress.finished" to listOf("true", "false"), "Store.name" to Usage.STORES, "Search.kind" to SearchKind.entries.map { it.word }, "Club.via" to ClubVia.entries.map { it.word },
            "Discussion.kind" to DiscussionKind.entries.map { it.word },
        )
        // The rest comes with its screen, the reader.
        assertEquals(setOf("Reader.kind"), website.keys - android.keys)
        for ((detail, words) in android) assertEquals(detail, website[detail], words)
    }

    @Test fun `each signal has the details the website gives it`() {
        val website = known<Map<String, List<String>>>("usage-details")
        val signals = listOf(
            Signal.viewed(Screen.Home), Signal.errorShown(Screen.Library), Signal.bookAdded("reading", BookVia.Series, comic = true)!!,
            Signal.progressLogged("ebook", ProgressMode.Left, ProgressVia.Timer, finished = false)!!, Signal.storeOpened("libby"), Signal.searchNoResults(SearchKind.Comic), Signal.Onboarded, Signal.FeedbackSent, Signal.clubJoined(ClubVia.InAppInvite),
            Signal.discussionPosted(DiscussionKind.Reply),
        )
        for (signal in signals) {
            val allowed = website.getValue(signal.type.word)
            assertEquals(signal.type.word, allowed.keys, signal.details.keys)
            for ((detail, word) in signal.details) assert(word in allowed.getValue(detail)) { "$detail can't be $word" }
        }
    }

    @Test fun `what isn't on a list isn't sent`() {
        assertNull(Signal.bookAdded("Beloved", BookVia.Search, comic = false))
        assertNull(Signal.progressLogged("Beloved", ProgressMode.Page, ProgressVia.Home, finished = false))
        assertEquals("other", Signal.storeOpened("https://a.shop/beloved").details["Store.name"])
    }

    @Test fun `tells how new an account is as the website does`() = replay<String?, String>("usage-account-age") { made ->
        Usage.accountAge(made?.let { runCatching { Instant.parse(it) }.getOrNull() }, now)
    }

    @Serializable
    private data class Counted(val send: Boolean, val next: String)

    @Test fun `counts a screen once a day as the website does`() = replay<String?, Counted>("usage-screens") { stored ->
        Usage.countOnce(stored, Screen.Home, "2026-12-31", "ana").let { (send, next) -> Counted(send, next) }
    }

    @Test fun `the same person has the same hash on every platform`() {
        val website = "889326ef650b45c84d253a9278aad577bd28ed8ec8a33523aedf631ce39a7837"
        assertEquals(website, Usage.hash("6f1c2a3e-1111-4a2b-9c3d-123456789abc"))
        assertEquals(website, Usage.hash("6F1C2A3E-1111-4A2B-9C3D-123456789ABC"))
    }

    @Test fun `names a text size as the iPhone does`() = assertEquals(
        listOf("XS", "S", "L", "XL", "XXXL", "XXXL", "AccessibilityM", "AccessibilityL", "AccessibilityXXXL"),
        listOf(0.8f, 0.85f, 1f, 1.15f, 1.3f, 1.5f, 1.7f, 2f, 9f).map(Usage::textSize),
    )

    @Test fun `knows where a book was added and progress logged`() {
        assertEquals(listOf(BookVia.Search, BookVia.Search, BookVia.Search), listOf(Screen.Search, Screen.FindABook, Screen.Author).map(BookVia::from))
        assertEquals(BookVia.BookPage, BookVia.from(Screen.Book))
        assertEquals(listOf(BookVia.Discover, BookVia.Discover, BookVia.Discover, BookVia.Discover), listOf(Screen.Discover, Screen.Awards, Screen.HelpMePick, Screen.Home).map(BookVia::from))
        assertEquals(BookVia.Series, BookVia.from(Screen.Series))
        assertEquals(BookVia.Other, BookVia.from(Screen.Library))
        assertEquals(listOf(ProgressVia.Home, ProgressVia.BookPage, ProgressVia.Other), listOf(Screen.Home, Screen.Book, Screen.Library).map(ProgressVia::from))
    }

    @Test fun `a message to the counter holds the shared details and the signal's own`() {
        val facts = Usage.Facts(version = "1.2", build = "7", model = "Google Pixel 9", system = "16")
        val who = Usage.Who("ana", "visit", madeAt = Instant.parse("2026-12-28T12:00:00Z"))
        val sent = Json.parseToJsonElement(Usage.message(Signal.viewed(Screen.Home), who, facts, Usage.Now("phone", "paper", "L"), test = true, now)).jsonObject
        assertEquals(listOf("appID", "clientUser", "sessionID", "type", "isTestMode", "payload"), sent.keys.toList())
        assertEquals(listOf(Usage.APP, "ana", "visit", "Screen.viewed", "true"), listOf("appID", "clientUser", "sessionID", "type", "isTestMode").map { sent.getValue(it).jsonPrimitive.content })
        val details = known<Map<String, String>>("usage-platform").getValue("android") + mapOf(
            "BookWorms.layout" to "phone", "BookWorms.theme" to "paper", "BookWorms.accountAge" to "first week", "TelemetryDeck.Device.modelName" to "Google Pixel 9",
            "TelemetryDeck.Device.systemVersion" to "16", "TelemetryDeck.AppInfo.version" to "1.2", "TelemetryDeck.AppInfo.buildNumber" to "7",
            "TelemetryDeck.Accessibility.preferredContentSizeCategory" to "L", "Screen.name" to "Home",
        )
        assertEquals(details, sent.getValue("payload").jsonObject.mapValues { it.value.jsonPrimitive.content })
        assertEquals(2, Json.parseToJsonElement(Usage.batch(listOf("{}", "{}"))).jsonArray.size)
    }

    @Test fun `a theme it doesn't know is the phone's`() = assertEquals(listOf("night", "paper", "system", "system", "system"), listOf("night", "paper", "system", "sepia", null).map(Usage::theme))
}
