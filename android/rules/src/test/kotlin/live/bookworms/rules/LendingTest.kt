package live.bookworms.rules

import java.time.ZoneId
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test

/** Paper books friends lend each other, from the rows as the database hands them over. */
class LendingTest {
    private val priya = Person("priya", "priya", "Priya Nair")

    private val JsonElement.mine get() = MyCopy.all(listed).single()
    private val JsonElement.held get() = Borrowing.all(listed).single()
    private val JsonElement.copy get() = FriendCopy.all(listed).single()
    private val JsonElement.listed get() = kotlinx.serialization.json.JsonArray(listOf(this))

    @Serializable
    private data class Dated(val row: JsonElement, val today: String)

    @Serializable
    private data class Day(val day: String?, val today: String)

    @Serializable
    private data class Words(
        val promise: String, val privateBook: String, val hiddenLibrary: String, val paperOnly: String, val free: String, val emptyTitle: String, val saidNotNow: String, val lentNow: String, val lentHidden: String,
    )

    @Test fun `the words that stay the same`() = replay<String, Words>("loan-words") {
        Lending.run { Words(PROMISE, PRIVATE_BOOK, HIDDEN_LIBRARY, PAPER_ONLY, FREE, EMPTY_TITLE, SAID_NOT_NOW, LENT_NOW, LENT_HIDDEN) }
    }

    @Serializable
    private data class Mine(
        val copy: String, val title: String, val on: Boolean, val remind: Int?, val note: String?, val kept: Boolean, val loan: List<String?>?, val waiting: List<List<String?>>,
    )

    @Test fun `what of your copies can be read`() = replay<JsonElement, List<Mine>>("loan-rows-mine") { rows ->
        MyCopy.all(rows).map { copy ->
            Mine(
                copy.copyId, copy.book.title, copy.on, copy.remindDays, copy.note, copy.kept,
                copy.loan?.let { listOf(it.id, it.person?.displayName, it.dueOn, "${it.askedBack}") }, copy.waiting.map { listOf(it.id, it.person?.displayName, it.message) },
            )
        }
    }

    @Test fun `what of your borrowed books can be read`() = replay<JsonElement, List<List<String?>>>("loan-rows-borrowed") { rows ->
        Borrowing.all(rows).map { listOf(it.id, "${it.lent}", it.copyId, it.owner?.displayName, it.myBookId, it.dueOn, it.note) }
    }

    @Test fun `what of friends' copies can be read`() = replay<JsonElement, List<List<String?>>>("loan-rows-friends") { rows ->
        FriendCopy.all(rows).map { copy ->
            listOf(copy.copyId, copy.owner.displayName, copy.state.key, copy.holder?.displayName, copy.percent?.let { "%.2f".format(it) }, copy.myRequest, copy.waiting.joinToString(" ") { "${it.me}" })
        }
    }

    @Test fun `what of the free books can be read`() = replay<JsonElement, List<List<String>>>("loan-rows-free") { rows -> FreeToSend.all(rows).map { listOf(it.book.id, it.formats) } }

    @Test fun `a day, with the year only when it's far off`() = replay<Day, String>("loan-days") { Lending.day(it.day!!, it.today) }
    @Test fun `how long each has it`() = replay<Int?, String>("loan-times") { Lending.time(it) }
    @Test fun `when it's due`() = replay<Day, String>("loan-dues") { Lending.due(it.day, it.today) }

    @Serializable
    private data class Holder(val name: String?, val percent: Double?)

    @Test fun `who has it, and how far they are as far as you may know`() = replay<Holder, String>("loan-holders") { (name, percent) -> Lending.holder(name?.let { Person("x", it, it) }, percent) }
    @Test fun `a book's row answers in a word`() = replay<JsonElement?, String>("loan-row-values") { Lending.rowValue(it?.takeIf { row -> row != kotlinx.serialization.json.JsonNull }?.mine) }

    @Serializable
    private data class Entry(val id: String, @SerialName("book_id") val bookId: String, val status: String, val format: String?)

    @Serializable
    private data class Menu(val entry: Entry, val lending: JsonElement, val borrowing: JsonElement)

    @Serializable
    private data class Offered(val on: Boolean, val value: String)

    @Test fun `the menu behind a book`() = replay<Menu, Offered?>("loan-menus") { (entry, lending, borrowing) ->
        Lending.menu(entry.id, entry.bookId, entry.status, entry.format, MyCopy.all(lending), Borrowing.all(borrowing))?.let { Offered(it.on, it.value) }
    }

    @Serializable
    private data class Line(val title: String, val detail: String?)

    @Test fun `whose it is and when it goes back`() = replay<Dated, Line>("loan-borrowed-lines") { Lending.borrowed(it.row.held, it.today).run { Line(title, detail) } }
    @Test fun `more time in the last week only`() = replay<Dated, Boolean>("loan-more-time") { Lending.moreTime(it.row.held, it.today) }

    @Serializable
    private data class Offer(val title: String, val detail: String, val action: String)

    @Test fun `a friend's copy as an offer`() = replay<Dated, Offer>("loan-offers") { Lending.offer(it.row.copy, it.today).run { Offer(title, detail, action.label) } }

    @Serializable
    private data class Now(val who: String?, val title: String, val detail: String)

    @Test fun `who has it at the top of the waitlist`() = replay<Dated, Now?>("loan-nows") { Lending.now(it.row.copy, it.today)?.run { Now(person?.displayName, title, detail) } }

    @Serializable
    private data class Label(val title: String, val percent: Double?, val who: String?, val words: String)

    private fun ShelfLabel.all() = Label(title, (second as? SecondLine.Progress)?.percent, who?.displayName, words)

    @Test fun `the label under a friend's copy`() = replay<Dated, Label>("loan-labels-friends") { Lending.label(it.row.copy, it.today).all() }
    @Test fun `the label under your own copy`() = replay<Dated, Label>("loan-labels-mine") { Lending.label(it.row.mine, it.today).all() }
    @Test fun `the label under a borrowed book`() = replay<Dated, Label>("loan-labels-borrowed") { Lending.label(it.row.held, it.today).all() }

    @Serializable
    private data class Shelf(val title: String, val copies: List<String>)

    @Test fun `what's free to ask for, then what's out`() = replay<JsonElement, List<Shelf>>("loan-friend-shelves") { rows -> Lending.shelves(FriendCopy.all(rows)).map { Shelf(it.title, it.copies.map { copy -> copy.copyId }) } }
    @Test fun `the friends who lend`() = replay<JsonElement, List<List<String>>>("loan-friends") { rows -> Lending.friends(FriendCopy.all(rows)).map { listOf(it.person.displayName, "${it.count}") } }
    @Test fun `the row on Social`() = replay<JsonElement, Line>("loan-rows-social") { rows -> Lending.row(FriendCopy.all(rows)).run { Line(title, detail) } }

    @Serializable
    private data class Known(val lending: JsonElement, val borrowing: JsonElement, val entries: List<Having> = emptyList(), val today: String)

    @Serializable
    private data class Having(val id: String, @SerialName("book_id") val bookId: String)

    @Serializable
    private data class Own(val name: String, val groups: List<OwnGroup>)

    @Serializable
    private data class OwnGroup(val title: String, val copies: List<List<String>>)

    @Test fun `the Library's own two shelves`() = replay<Known, List<Own>>("loan-own-shelves") { (lending, borrowing, entries, today) ->
        Lending.ownShelves(MyCopy.all(lending), Borrowing.all(borrowing), entries.map { it.id to it.bookId }, today).map { shelf ->
            Own(shelf.kind.label, shelf.groups.map { group -> OwnGroup(group.title, group.labels.map { (id, label) -> listOf(id, label.words) }) })
        }
    }

    @Test fun `what waits for you`() = replay<Known, List<List<String>>>("loan-inbox") { (lending, borrowing, _, today) ->
        Lending.inbox(MyCopy.all(lending), Borrowing.all(borrowing), today).map { listOf(it.id, Lending.line(it, today)) }
    }

    @Serializable
    private data class Refusal(val message: String, val hint: String?)

    @Test fun `the database's own words, and nothing technical`() = replay<Refusal, String>("loan-errors") { Lending.says(it.message, it.hint) }

    @Test fun `when somebody asked, on this phone's day`() {
        assertEquals("Asked Dec 24", Lending.asked("2026-12-24T10:00:00Z", "2026-12-26", ZoneId.of("UTC")))
        assertEquals("Asked Dec 23", Lending.asked("2026-12-24T03:00:00.5+00:00", "2026-12-26", ZoneId.of("America/New_York")))
        assertEquals(null, Lending.asked("", "2026-12-26", ZoneId.of("UTC")))
    }

    @Test fun `any other label in words`() {
        assertEquals("34%", ShelfLabel(null, "Dune", SecondLine.Progress(34.9), null).words)
        assertEquals("With Priya, 34%", ShelfLabel(null, "Dune", SecondLine.Progress(34.9), null, priya).words)
        assertEquals("", ShelfLabel(null, "Dune", SecondLine.Stars(8), null, priya).words)
    }

    @Test fun `somebody without a name goes by their username`() {
        val row = kotlinx.serialization.json.buildJsonObject { put("id", JsonPrimitive("x")); put("username", JsonPrimitive("x_reads")) }
        assertEquals(Person("x", "x_reads", "x_reads"), Lending.person(row))
        assertEquals(null, Lending.person(JsonPrimitive("x")))
    }
}
