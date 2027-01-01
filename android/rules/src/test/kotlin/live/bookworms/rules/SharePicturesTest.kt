package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SharePicturesTest {
    @Test fun `the shapes and looks the website draws`() {
        replay<String, List<String>>("share-looks") { if (it == "shapes") PictureShape.entries.map { shape -> shape.key } else PictureLook.entries.map { look -> look.key } }
        assertEquals(PictureShape.Tall, PictureShape.of("tall"))
        assertNull(PictureShape.of("wide"))
        assertEquals(PictureLook.Paper, PictureLook.of("paper"))
        assertNull(PictureLook.of(null))
    }

    @Serializable
    data class Said(val label: String, val note: String, val alt: String)

    private fun Moment.said() = Said(label, note, alt)

    @Test fun `each says what it is`() {
        replay<String, Said>("share-words") { key -> Moment.Reading(ReadingPicture.entries.first { it.key == key }).said() }
        replay<Int, Said>("share-color-words") { Moment.YearColor(it).said() }
        // Only the apps have words for these (ShareCard.swift).
        assertEquals(Said("My 5-day streak", "The picture shows your streak and the last four weeks. It doesn't name you.", "A 5-day reading streak on a picture"), Moment.Streak(5).said())
        assertEquals(Said("My 2026 in books", "Every book you finished that year counts, imports included. It doesn't name you.", "The books you finished in 2026 on a picture"), Moment.Year(2026).said())
        assertEquals(
            Said("My month in books", "Imported books count as finished. Pages, time and days come from what you logged. It doesn't name you.", "Your reading in November 2026 on a picture"),
            Moment.Month("2026-11", "November 2026", listOf("books"), true).said(),
        )
        assertEquals(Said("Share as picture", "The picture shows the book, your rating and how long it took. It doesn't name you.", "Emma, finished, on a picture"), Moment.Finished("e", "Emma").said())
        assertEquals(Said("Share as picture", "The picture shows your portrait as it reads on your page. It doesn't name you.", "Your reader portrait on a picture"), Moment.Portrait.said())
    }

    @Serializable
    data class MatchWords(val label: String, val note: String, val alt: String, val names: String)

    @Test fun `a reading match says whether it names you both`() = replay<Boolean, MatchWords>("match-words") { named ->
        Moment.Match("ana", named).run { MatchWords(label, note, alt, Moment.Match.NAMES) }
    }

    @Serializable
    data class CardAsked(val side: String, val named: Boolean)

    @Serializable
    data class CardWords(val sides: String, val side: String, val note: String, val link: String, val prompt: String, val only: String)

    @Test fun `each side of the library card says what's on it and where its link leads`() = replay<CardAsked, CardWords>("library-card-words") { (key, named) ->
        val side = CardSide.entries.first { it.name.lowercase() == key }
        val card = side.moment("sam", named)
        CardWords(CardSide.NAME, side.label, card.note, card.link("https://bookworms.live")!!.let { if (it.endsWith(".live")) "$it/" else it }, CardSide.LINK_PROMPT, CardSide.LINK)
    }

    @Test fun `while one side is drawn the other stays, and it's said which names you`() {
        assertEquals(1, CardSide.entries.flatMap { side -> listOf(true, false).map { side.moment("sam", it).plain } }.toSet().size)
        assertEquals("Your library card, with your name, on a picture", Moment.LibraryCard("sam").alt)
        assertEquals("Your library card, without your name, on a picture", Moment.LibraryCard("sam", named = false).alt)
        assertEquals("The back of your library card, with your latest finishes stamped in, on a picture to share", Moment.CheckoutCard("sam").alt)
    }

    @Test fun `only the bookmark is cut out`() {
        assertTrue(Moment.Reading(ReadingPicture.Bookmark).cutOut)
        assertEquals(listOf(false, false, false), listOf(Moment.Reading(ReadingPicture.Stack), Moment.Streak(2), Moment.Finished("e", "Emma")).map { it.cutOut })
    }

    @Test fun `a book's picture goes with its page, the others with the website`() {
        assertEquals("https://bookworms.live/books/e", Moment.Finished("e", "Emma").link("https://bookworms.live"))
        assertEquals("https://bookworms.live", Moment.Streak(5).link("https://bookworms.live"))
        assertEquals("https://bookworms.live/books/e", Moment.ClubPick("cb", "e", "Tidewater", "Emma").link("https://bookworms.live"))
        assertEquals("https://bookworms.live/books/e", Moment.ClubFinish("cb", "e", "Tidewater").link("https://bookworms.live"))
    }

    @Test fun `a club's pictures say what's on them`() {
        assertEquals(Said("Share as picture", "Shows the club's name, the book, the finish-by date and the next meeting's time, never its place.", "Tidewater reading Emma, on a picture"), Moment.ClubPick("cb", "e", "Tidewater", "Emma").said())
        replay<String, Said>("club-finish-words") { Moment.ClubFinish("cb", "e", it).said() }
    }

    @Test fun `files are named like the website's`() = replay<JsonArray, String>("share-files") { (kind, name) ->
        val said = name.jsonPrimitive.content
        when (kind.jsonPrimitive.content) {
            "finished" -> Moment.Finished("e", said)
            "streak" -> Moment.Streak(5)
            "year" -> Moment.Year(said.toInt())
            "year_color" -> Moment.YearColor(said.toInt())
            "month" -> Moment.Month("2026-11", said, emptyList(), false)
            "reading_match" -> Moment.Match("ana", false)
            "portrait" -> Moment.Portrait
            "library_card" -> Moment.LibraryCard("sam")
            "checkout_card" -> Moment.CheckoutCard("sam")
            "club_pick" -> Moment.ClubPick("cb", "e", said, "Emma")
            "club_finish" -> Moment.ClubFinish("cb", "e", said)
            "club_card" -> Moment.ClubCard("c", said)
            "club_showing" -> Moment.ClubShowing("c", said, upNext = false, code = "ABCDE23456")
            else -> Moment.Reading(ReadingPicture.entries.first { it.key == kind.jsonPrimitive.content })
        }.fileName
    }

    @Serializable
    data class Day(val today: DayActivity? = null, val finished: Int)

    @Test fun `what you read and finished says which things there are`() = replay<Day, List<String>>("share-reading-pictures") { SharePictures.things(it.today, it.finished).map { thing -> thing.key } }

    @Serializable
    data class Years(val today: String, val year: Counted, val allTime: Counted)

    @Test fun `a year in color takes enough days or books`() = replay<Years, List<Int>>("share-years-in-color") { SharePictures.inColor(it.today, it.year, it.allTime) }

    @Test fun `what Stats offers, in order`() {
        val read = DayActivity("2027-01-02", pages = 12)
        assertEquals(
            listOf("Today's bookmark", "My latest finishes, stacked", "My top shelf", "My 5-day streak", "My 2026 in books", "My 2027 in books", "My 2026 in color"),
            SharePictures.offered("2027-01-02", read, streak = 5, year = Counted(2, 1), all = Counted(400, 90)).map { it.label },
        )
        assertEquals("last year's in January, also when it had none", listOf(Moment.Year(2026)), SharePictures.offered("2027-01-31", null, 0, Counted(0, 0), Counted(0, 0)))
        assertEquals(emptyList<Moment>(), SharePictures.offered("2027-02-01", null, 0, Counted(0, 0), Counted(0, 0)))
    }
}
