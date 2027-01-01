package live.bookworms.rules

import java.time.ZoneId
import kotlinx.serialization.json.JsonElement

// Paper books and comics friends lend each other (src/domain/lending.ts). One copy, one reader at a
// time, and it's always its owner's. The database decides who sees what and who gets it next.

/** Somebody who asked for a copy of yours, in the order they asked. [person] is null when you may not see them. */
data class LoanRequest(val id: String, val person: Person?, val askedAt: String, val message: String?)

/** A copy of yours that's out. [percent] only comes when they let you see it. */
data class Loan(val id: String, val person: Person?, val dueOn: String?, val askedBack: Boolean, val percent: Double?)

/** One of your copies: [on] the lending shelf, out with a friend, or both. [kept] is yours until you lend it again. */
data class MyCopy(
    val copyId: String, val book: SpaceBook, val on: Boolean = true, val remindDays: Int? = null, val note: String? = null, val kept: Boolean = false, val loan: Loan? = null, val waiting: List<LoanRequest> = emptyList(),
) {
    companion object {
        /** All that can be read: a row that can't be is left out alone. */
        fun all(rows: JsonElement?): List<MyCopy> = rows.items.mapNotNull { row ->
            val parts = row.parts
            MyCopy(
                parts?.get("user_book_id").filled ?: return@mapNotNull null, SpaceBook.of(parts?.get("book")) ?: return@mapNotNull null,
                parts?.get("on").yes, parts?.get("remind_days").number?.toInt(), parts?.get("note").filled, parts?.get("kept").yes,
                parts?.get("loan").parts?.let { loan ->
                    loan["id"].text?.let { Loan(it, Lending.person(loan["person"]), loan["due_on"].day, loan["asked_back"].yes, loan["percent"].number) }
                },
                parts?.get("waiting").items.mapNotNull { one ->
                    val asked = one.parts
                    LoanRequest(asked?.get("id").text ?: return@mapNotNull null, Lending.person(asked?.get("person")), asked?.get("asked_at").text.orEmpty(), asked?.get("message").filled)
                },
            )
        }
    }
}

/** A friend's copy you have ([lent]), or have asked for. [myBookId] is the edition of it in your library. */
data class Borrowing(
    val id: String, val lent: Boolean, val copyId: String, val owner: Person?, val book: SpaceBook, val myBookId: String? = null,
    val dueOn: String? = null, val askedBack: Boolean = false, val askBackNote: String? = null, val note: String? = null,
) {
    companion object {
        fun all(rows: JsonElement?): List<Borrowing> = rows.items.mapNotNull { row ->
            val parts = row.parts
            val status = parts?.get("status").text
            if (status != "asked" && status != "lent") return@mapNotNull null
            Borrowing(
                parts?.get("id").filled ?: return@mapNotNull null, status == "lent", parts?.get("user_book_id").filled ?: return@mapNotNull null, Lending.person(parts?.get("owner")),
                SpaceBook.of(parts?.get("book")) ?: return@mapNotNull null, parts?.get("my_book_id").filled, parts?.get("due_on").day, parts?.get("asked_back").yes, parts?.get("ask_back_note").filled, parts?.get("note").filled,
            )
        }
    }
}

/** Somebody on a copy's waitlist, or you. */
data class Waiter(val person: Person?, val me: Boolean, val askedAt: String)

/** Where a friend's copy is. [Kept] is at home, but not free. */
enum class CopyState(val key: String) {
    Home("home"), Out("out"), Kept("kept");

    companion object {
        fun of(key: String?) = entries.find { it.key == key } ?: Home
    }
}

/** A copy a friend would lend you. [holder] and [percent] only come when you may see that reader. */
data class FriendCopy(
    val copyId: String, val owner: Person, val book: SpaceBook, val state: CopyState = CopyState.Home, val remindDays: Int? = null, val dueOn: String? = null, val withMe: Boolean = false,
    val holder: Person? = null, val percent: Double? = null, val waiting: List<Waiter> = emptyList(), val myRequest: String? = null, val notNow: Boolean = false,
) {
    /** Your place on the waitlist, from 1. */
    val place: Int? get() = waiting.indexOfFirst { it.me }.takeIf { it >= 0 }?.plus(1)

    /** Out or kept, and not with you: it stands back a little. */
    val away: Boolean get() = state != CopyState.Home && !withMe

    companion object {
        fun all(rows: JsonElement?): List<FriendCopy> = rows.items.mapNotNull { row ->
            val parts = row.parts
            FriendCopy(
                parts?.get("user_book_id").filled ?: return@mapNotNull null, Lending.person(parts?.get("owner")) ?: return@mapNotNull null, SpaceBook.of(parts?.get("book")) ?: return@mapNotNull null,
                CopyState.of(parts?.get("state").text), parts?.get("remind_days").number?.toInt(), parts?.get("due_on").day, parts?.get("with_me").yes, Lending.person(parts?.get("holder")), parts?.get("percent").number,
                parts?.get("waiting").items.mapNotNull { it.parts }.map { Waiter(Lending.person(it["person"]), it["me"].yes, it["asked_at"].text.orEmpty()) }, parts?.get("my_request").filled, parts?.get("not_now").yes,
            )
        }
    }
}

/** A book out of copyright, with a free edition to send to anyone. */
data class FreeToSend(val book: SpaceBook, val ebook: Boolean, val audiobook: Boolean) {
    val formats: String get() = if (ebook && audiobook) "Ebook and audiobook" else if (audiobook) "Audiobook" else "Ebook"

    companion object {
        fun all(rows: JsonElement?): List<FreeToSend> = rows.items.mapNotNull { row -> SpaceBook.of(row)?.let { FreeToSend(it, row.parts?.get("ebook").yes, row.parts?.get("audiobook").yes) } }
    }
}

private val JsonElement?.filled: String? get() = text?.takeIf { it.isNotEmpty() }
private val DAY = Regex("""^\d{4}-\d{2}-\d{2}""")
private val JsonElement?.day: String? get() = text?.let { DAY.find(it)?.value }

/** When whoever has it is reminded. */
enum class Remind(val days: Int?, val label: String) { Two(14, "2 weeks"), Four(28, "4 weeks"), Never(null, "No date") }

/** "Lend this copy" in the menu behind a book: [on] the shelf or out, and the short answer under it. */
data class LendMenu(val on: Boolean, val value: String)

data class LoanLine(val title: String, val detail: String?)

/** What the button on a friend's copy does. */
enum class BorrowAction(val label: String) { Open("Open"), See("See"), Ask("Ask"), Join("Join waitlist") }

data class BorrowOffer(val title: String, val detail: String, val action: BorrowAction)

data class FriendShelf(val title: String, val copies: List<FriendCopy>)

/** A friend who lends, with how many. */
data class Lender(val person: Person, val count: Int)

data class WaitlistNow(val person: Person?, val title: String, val detail: String)

/** One of the Library's own two shelves. */
enum class LoanKind(val key: String, val label: String) { Lending("lending", "Lending"), Borrowed("borrowed", "Borrowed") }

/** Its books by the id of each copy in your library, in order, with what each says. */
data class LoanGroup(val title: String, val labels: Map<String, ShelfLabel>)

data class LoanShelf(val kind: LoanKind, val groups: List<LoanGroup>) {
    val count: Int get() = groups.sumOf { it.labels.size }
}

/** Something to answer: a friend who asked for a book that's home, with how many [more] wait, or a book that should go back soon. */
sealed interface LoanWaiting {
    val id: String

    data class Request(val copy: MyCopy, val request: LoanRequest, val more: Int) : LoanWaiting {
        override val id get() = request.id
    }

    data class Return(val loan: Borrowing) : LoanWaiting {
        override val id get() = loan.id
    }
}

object Lending {
    /** The longest note for whoever has it, and the longest message. */
    const val NOTE = 140
    const val MESSAGE = 200

    /** What a copy starts with when you lend it from its menu. */
    const val REMIND_FIRST = 28

    /** Two more weeks can be asked for in the last one, and the last three days wait among what's for you. */
    private const val LAST_WEEK = 7
    private const val SOON = 3

    const val PROMISE = "It is always your book. You say yes to each person, you can ask for it back at any time, and it comes to you before anyone waiting."
    const val PRIVATE_BOOK = "This book is private, so friends can't see it or borrow it. Turn off Private to lend it."
    const val HIDDEN_LIBRARY = "Your library is set to Only me, so friends won't see this until you share it in Settings."
    const val PAPER_ONLY = "For the paper book or comic on your shelf, not a file."
    const val FREE = "Out of copyright in the US, so there's no waiting and nothing to give back. Your friend gets a link to the free edition."
    const val EMPTY_TITLE = "Nothing to borrow yet"
    const val EMPTY = "When a friend marks a paper book or comic they'd lend, it stands here. To lend one of yours, hold it in your Library and choose Lend this copy."
    const val SAID_NOT_NOW = "Not now. They can ask again in two weeks."
    const val LENT_NOW = "Friends can now borrow your paper copy"
    const val LENT_HIDDEN = "On your lending shelf. Friends will see it once you share your library."

    fun person(stored: JsonElement?): Person? = stored.parts?.let { one ->
        val username = one["username"].text ?: return null
        Person(one["id"].text ?: return null, username, one["display_name"].filled ?: username, one["avatar_url"].filled)
    }

    fun first(person: Person?, unknown: String = "A friend"): String = person?.let { Words.firstName(it.displayName).ifEmpty { null } } ?: unknown

    /** "Jan 9", with the year when it's far off and not this one. */
    fun day(day: String, today: String): String = Days.text(day, if (day.take(4) == today.take(4) || day < Days.addDays(today, 180)) "MMM d" else "MMM d, yyyy")

    /** "Asked Dec 24". */
    fun asked(at: String, today: String, zone: ZoneId): String? = runCatching { Days.dayKey(at, zone.id) }.getOrNull()?.let { "Asked ${day(it, today)}" }

    /** How long each reader has it. */
    fun time(days: Int?): String = if (days == null) "No return date" else "${days / 7} weeks each"

    fun due(day: String?, today: String): String = if (day == null) "No return date" else "${if (day < today) "Was due" else "Due back"} ${day(day, today)}"

    /** How far they are only when it may be known, and never that they haven't started. */
    fun holder(person: Person?, percent: Double?): String = first(person) + when {
        percent == null || percent <= 0 -> " has it"
        percent >= 100 -> " finished it"
        else -> " is ${Percent.text(percent)} in"
    }

    private fun waiting(count: Int) = "$count waiting"

    // Your copies

    /** The short answer on a book's "Lend this copy". */
    fun rowValue(copy: MyCopy?): String = when {
        copy?.loan != null -> "With ${first(copy.loan.person)}"
        copy == null || !copy.on -> "Off"
        copy.kept -> "Yours for now"
        copy.waiting.size == 1 -> "${first(copy.waiting.single().person)} asked"
        copy.waiting.isNotEmpty() -> waiting(copy.waiting.size)
        else -> "Friends can borrow it"
    }

    /** Null when there's no paper copy of yours to lend. One that's on the shelf already keeps its row, whatever it is. */
    fun menu(copyId: String, bookId: String, status: String, format: String?, lending: List<MyCopy>, borrowing: List<Borrowing>): LendMenu? {
        val copy = lending.find { it.copyId == copyId }
        val paper = status != "want_to_read" && (format ?: "physical") == "physical"
        if (copy == null && (!paper || borrowed(bookId, borrowing) != null)) return null
        return LendMenu(copy != null && (copy.on || copy.loan != null), rowValue(copy))
    }

    /** The friend's copy behind a book of your library. */
    fun borrowed(bookId: String, borrowing: List<Borrowing>): Borrowing? = borrowing.find { it.lent && it.myBookId == bookId }

    /** The friend's copy behind a book's page: also on the page of their own edition, when yours is another or you have none. */
    fun onPage(bookId: String, borrowing: List<Borrowing>): Borrowing? = borrowed(bookId, borrowing) ?: borrowing.find { it.lent && it.book.id == bookId }

    fun label(copy: MyCopy, today: String): ShelfLabel {
        val loan = copy.loan
        val second = when {
            loan?.percent != null && loan.percent > 0 -> SecondLine.Progress(loan.percent)
            loan != null -> SecondLine.Text(if (loan.dueOn != null && loan.dueOn >= today) "Back ${day(loan.dueOn, today)}" else "With ${first(loan.person)}")
            else -> SecondLine.Text(if (copy.kept) "Yours for now" else if (copy.waiting.isNotEmpty()) waiting(copy.waiting.size) else "At home")
        }
        return ShelfLabel(null, copy.book.title, second, null, loan?.person)
    }

    // What you borrowed

    /** Whose it is and when it goes back. */
    fun borrowed(loan: Borrowing, today: String): LoanLine {
        if (loan.askedBack) return LoanLine("${first(loan.owner)} asked for it back", loan.askBackNote?.let(::quoted) ?: "Give it back when you next see each other.")
        val due = loan.dueOn?.let { "${if (it < today) "Was due" else "Goes back by"} ${day(it, today)}" }
        return LoanLine("Borrowed from ${first(loan.owner)}", listOfNotNull(due, loan.note?.let(::quoted)).joinToString(" · ").ifEmpty { null })
    }

    fun quoted(words: String) = "“$words”"

    fun moreTime(loan: Borrowing, today: String): Boolean = loan.lent && !loan.askedBack && loan.dueOn != null && loan.dueOn <= Days.addDays(today, LAST_WEEK)

    fun label(loan: Borrowing, today: String): ShelfLabel {
        val words = when {
            loan.askedBack -> "Asked back"
            loan.dueOn == null -> first(loan.owner)
            loan.dueOn < today -> "Was due ${day(loan.dueOn, today)}"
            else -> "By ${day(loan.dueOn, today)}"
        }
        return ShelfLabel(null, loan.book.title, SecondLine.Text(words), null, loan.owner)
    }

    // What friends would lend

    /** A friend's copy as one offer: how things stand, and what the button does. */
    fun offer(copy: FriendCopy, today: String): BorrowOffer {
        val owner = "${first(copy.owner)}'s"
        val place = copy.place
        if (copy.withMe) return BorrowOffer("You have $owner copy", due(copy.dueOn, today), BorrowAction.Open)
        if (copy.myRequest != null && place != null) {
            return BorrowOffer("You asked for $owner copy", if (place == 1 && copy.state == CopyState.Home) "Waiting for ${first(copy.owner)} to say yes" else "You're ${Words.ordinal(place)} on the waitlist", BorrowAction.Open)
        }
        val where = when (copy.state) {
            CopyState.Home -> "At home now"
            CopyState.Kept -> "${first(copy.owner)} is keeping it for now"
            CopyState.Out -> listOfNotNull(holder(copy.holder, copy.percent), copy.stillDue(today)?.let { "due back ${day(it, today)}" }).joinToString(", ")
        }
        return BorrowOffer(
            "Borrow $owner copy", listOfNotNull(where, copy.waiting.size.takeIf { it > 0 }?.let(::waiting)).joinToString(" · "),
            if (copy.notNow) BorrowAction.See else if (copy.state == CopyState.Home && copy.waiting.isEmpty()) BorrowAction.Ask else BorrowAction.Join,
        )
    }

    private fun FriendCopy.stillDue(today: String) = dueOn?.takeIf { it >= today }

    /** What you can ask for now, then what's out: with you first, then what you wait for. */
    fun shelves(copies: List<FriendCopy>): List<FriendShelf> {
        val (home, out) = copies.partition { it.state == CopyState.Home }
        return listOf(
            FriendShelf("Ask to borrow", home), FriendShelf("Lent out", out.sortedWith(compareByDescending<FriendCopy> { it.withMe }.thenByDescending { it.myRequest != null })),
        ).filter { it.copies.isNotEmpty() }
    }

    /** The friends who lend, by name. */
    fun friends(copies: List<FriendCopy>): List<Lender> = copies.groupBy { it.owner.id }.values.map { Lender(it.first().owner, it.size) }.sortedBy { Sorting.Key(it.person.displayName) }

    /** Whose it is, or who has it. */
    fun label(copy: FriendCopy, today: String): ShelfLabel {
        val place = copy.place
        val words = when {
            copy.withMe -> "With you"
            place != null -> if (place == 1 && copy.state == CopyState.Home) "You asked" else "You're ${Words.ordinal(place)}"
            copy.state == CopyState.Home -> first(copy.owner)
            copy.state == CopyState.Kept -> "With ${first(copy.owner)}"
            copy.holder != null -> "With ${first(copy.holder)}"
            else -> copy.stillDue(today)?.let { "Back ${day(it, today)}" } ?: "Lent out"
        }
        val who = if (place != null) copy.owner else if (copy.withMe) null else if (copy.state == CopyState.Out) copy.holder else copy.owner
        return ShelfLabel(null, copy.book.title, SecondLine.Text(words), null, who)
    }

    /** The row on Social that opens the shelf. */
    fun row(copies: List<FriendCopy>): LoanLine {
        val ready = copies.count { it.state == CopyState.Home && it.myRequest == null }
        return LoanLine("Friends' lending shelf", if (ready > 0) "$ready you can borrow now" else if (copies.isNotEmpty()) "${copies.size} lent out, with a waitlist" else "Borrow paper books and comics")
    }

    /** Who has it now; null while it's free to ask for. */
    fun now(copy: FriendCopy, today: String): WaitlistNow? = when (copy.state) {
        CopyState.Home -> null
        CopyState.Kept -> WaitlistNow(copy.owner, "${first(copy.owner)} has it now", "Keeping it for a while. You can still join the waitlist.")
        CopyState.Out -> {
            val place = copy.percent?.takeIf { it > 0 && it < 100 }?.let { "${Percent.text(it)} in" }
            val line = listOfNotNull(place, copy.stillDue(today)?.let { "due back ${day(it, today)}" }).joinToString(", ")
            WaitlistNow(copy.holder, "${first(copy.holder)} has it now", line.replaceFirstChar { it.uppercaseChar() }.ifEmpty { due(null, today) })
        }
    }

    // Where they stand and wait

    /** Your Library's Lending and Borrowed, from your copies as the ids of each and of its book. One with nothing in it isn't there. */
    fun ownShelves(lending: List<MyCopy>, borrowing: List<Borrowing>, copies: List<Pair<String, String>>, today: String): List<LoanShelf> {
        val had = copies.associate { it.first to it.second }
        val byBook = copies.associate { it.second to it.first }
        val (out, home) = lending.filter { it.copyId in had }.partition { it.loan != null }
        fun group(title: String, of: List<MyCopy>) = LoanGroup(title, of.associate { it.copyId to label(it, today) })
        val held = borrowing.filter { it.lent }.mapNotNull { loan -> byBook[loan.myBookId]?.let { it to label(loan, today) } }
        return listOf(
            LoanShelf(LoanKind.Lending, listOf(group("With friends", out), group("At home", home)).filter { it.labels.isNotEmpty() }),
            LoanShelf(LoanKind.Borrowed, listOf(LoanGroup("From friends", held.toMap())).filter { it.labels.isNotEmpty() }),
        ).filter { it.groups.isNotEmpty() }
    }

    /** One line a copy, about who asked first. Nothing to answer while it's out, or while you keep it. */
    fun inbox(lending: List<MyCopy>, borrowing: List<Borrowing>, today: String): List<LoanWaiting> =
        lending.filter { it.on && it.loan == null && !it.kept && it.waiting.isNotEmpty() }.map { LoanWaiting.Request(it, it.waiting.first(), it.waiting.size - 1) } +
            borrowing.filter { it.lent && (it.askedBack || it.dueOn != null && it.dueOn <= Days.addDays(today, SOON)) }.map(LoanWaiting::Return)

    fun line(waiting: LoanWaiting, today: String): String = when (waiting) {
        is LoanWaiting.Request -> "${first(waiting.request.person)} would like to borrow it${if (waiting.more > 0) ", and ${waiting.more} more waiting" else ""}"
        is LoanWaiting.Return -> waiting.loan.run {
            val owner = first(owner)
            when {
                askedBack -> "$owner asked for it back"
                dueOn == null -> "Borrowed from $owner"
                dueOn < today -> "Was due back to $owner ${day(dueOn, today)}"
                else -> "Goes back to $owner by ${day(dueOn, today)}"
            }
        }
    }

    /** What the database refused: its own words, or a plain "try again". */
    fun says(message: String?, hint: String?): String = hint?.takeIf { it.isNotEmpty() && message?.startsWith("loan_") == true } ?: "That didn't go through. Try again."
}
