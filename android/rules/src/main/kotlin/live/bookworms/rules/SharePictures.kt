package live.bookworms.rules

import java.text.Normalizer
import java.util.Locale
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Square for a feed, tall for a story (src/domain/quote-card.ts). [aspect] is wide over tall. */
enum class PictureShape(val key: String, val label: String, val aspect: Float) {
    Square("square", "Square", 1f),
    Tall("tall", "Tall (stories)", 1080f / 1920);

    companion object {
        fun of(key: String?): PictureShape? = entries.find { it.key == key }
    }
}

enum class PictureLook(val key: String, val label: String) {
    Night("night", "Night"),
    Paper("paper", "Paper");

    companion object {
        fun of(key: String?): PictureLook? = entries.find { it.key == key }
    }
}

/** Three pictures drawn as things you own (src/domain/reading-pictures.ts). */
enum class ReadingPicture(val key: String, val label: String, val note: String, val alt: String, internal val file: String) {
    Bookmark(
        "bookmark", "Today's bookmark", "It has no background. Copy it, then paste it over a photo in your story.",
        "A bookmark with what you read today, to put over your own photo", "bookmark",
    ),
    Stack(
        "stack", "My latest finishes, stacked", "Each spine is as thick as its page count makes the book. Private books stay off.",
        "Your latest finished books as a stack of spines beside a ruler", "book-stack",
    ),
    TopShelf(
        "top_shelf", "My top shelf", "Your best-rated books. When two have the same stars, the one you finished last goes first. Private books stay off.",
        "Your best-rated books on a bookcase", "top-shelf",
    ),
}

/** Something of your reading that the website draws as a picture to share (src/domain/share-card.ts). None names you, but for a [Match] you ask to, and your library card until you switch your name off. */
@Serializable
sealed interface Moment {
    /** What the website calls it. */
    val kind: String

    /** On its button. */
    val label: String

    /** Under the picture. */
    val note: String

    /** What TalkBack says for the picture. */
    val alt: String
    val fileName: String

    /** The same without what a switch adds: until it's drawn again, the one before stays to look at. */
    val plain: Moment get() = this

    /** One shape without a background, to go over a photo of your own. */
    val cutOut: Boolean get() = false

    /** A page to send along, since nobody can tap what's written in a picture. Null when the picture goes alone. */
    fun link(website: String): String? = website

    /** Why it can't be drawn in a [shape]. */
    fun problem(shape: PictureShape): String? = null

    @Serializable
    @SerialName("finished")
    data class Finished(val bookId: String, val title: String) : Moment {
        override val kind get() = "finished"
        override val label get() = "Share as picture"
        override val note get() = "The picture shows the book, your rating and how long it took. It doesn't name you."
        override val alt get() = "$title, finished, on a picture"
        override val fileName get() = "${SharePictures.slug(title, "book")}-finished.png"
        override fun link(website: String) = "$website/books/$bookId"
    }

    @Serializable
    @SerialName("streak")
    data class Streak(val days: Int) : Moment {
        override val kind get() = "streak"
        override val label get() = "My $days-day streak"
        override val note get() = "The picture shows your streak and the last four weeks. It doesn't name you."
        override val alt get() = "A $days-day reading streak on a picture"
        override val fileName get() = "reading-streak.png"
    }

    @Serializable
    @SerialName("year")
    data class Year(val year: Int) : Moment {
        override val kind get() = "year"
        override val label get() = "My $year in books"
        override val note get() = "Every book you finished that year counts, imports included. It doesn't name you."
        override val alt get() = "The books you finished in $year on a picture"
        override val fileName get() = "$year-in-books.png"
    }

    /** A square for every day, in the color of the book you were reading (src/domain/year-color.ts). */
    @Serializable
    @SerialName("year_color")
    data class YearColor(val year: Int) : Moment {
        override val kind get() = "year_color"
        override val label get() = "My $year in color"
        override val note get() = "Days come from what you logged and, for books you brought in, from their start and finish dates. Days in a private book are plain."
        override val alt get() = "Your year as a square for every day, colored by the book you were reading"
        override val fileName get() = "$year-in-color.png"
    }

    @Serializable
    @SerialName("reading")
    data class Reading(val picture: ReadingPicture) : Moment {
        override val kind get() = picture.key
        override val label get() = picture.label
        override val note get() = picture.note
        override val alt get() = picture.alt
        override val fileName get() = "${picture.file}.png"
        override val cutOut get() = picture == ReadingPicture.Bookmark
    }

    /** A [month] (YYYY-MM) with the numbers to [show] and its covers or not ([MonthWraps]). */
    @Serializable
    @SerialName("month")
    data class Month(val month: String, val title: String, val show: List<String>, val covers: Boolean) : Moment {
        override val kind get() = "month"
        override val label get() = MonthWraps.TITLE
        override val note get() = "Imported books count as finished. Pages, time and days come from what you logged. It doesn't name you."
        override val alt get() = "Your reading in $title on a picture"
        override val fileName get() = "${SharePictures.slug(title, "month")}-in-books.png"
    }

    /** A passage from a book, tidied ([Quotes.clean]). Another reader's says no name either. */
    @Serializable
    @SerialName("quote")
    data class Quote(val body: String, val title: String, val author: String?, val coverUrl: String?, val bookId: String) : Moment {
        override val kind get() = "quote"
        override val label get() = "Share as picture"
        override val note get() = "The card names the book and its author, not you. Share sends a Book Worms link with the picture, so friends can join."
        override val alt get() = "The quote on a card"
        override val fileName get() = "${SharePictures.slug(title, "book")}-quote.png"
        override fun link(website: String) = "$website/books/$bookId"
        override fun problem(shape: PictureShape) = QuoteCards.problem(body, shape)
    }

    /** What a club reads. */
    @Serializable
    @SerialName("club_pick")
    data class ClubPick(val clubBookId: String, val bookId: String, val club: String, val title: String) : Moment {
        override val kind get() = "club_pick"
        override val label get() = "Share as picture"
        override val note get() = "Shows the club's name, the book, the finish-by date and the next meeting's time, never its place."
        override val alt get() = "$club reading $title, on a picture"
        override val fileName get() = "${SharePictures.slug(club, "club")}-pick.png"
        override fun link(website: String) = "$website/books/$bookId"
    }

    /** What a club's members thought of a book it finished, without who thought what (src/domain/club-finish.ts). */
    @Serializable
    @SerialName("club_finish")
    data class ClubFinish(val clubBookId: String, val bookId: String, val club: String) : Moment {
        override val kind get() = "club_finish"
        override val label get() = "Share how we rated it"
        override val note get() = "Shows the club's name and each rating as a dot, never whose it is. Ratings of private books stay off."
        override val alt get() = "The book your club finished, with everyone's rating as a dot on one line"
        override val fileName get() = "${SharePictures.slug(club, "club")}-ratings.png"
        override fun link(website: String) = "$website/books/$bookId"
    }

    /** What a club has read together (src/domain/club-room.ts). Its page is for members alone, so there's none to send along. */
    @Serializable
    @SerialName("club_card")
    data class ClubCard(val clubId: String, val club: String) : Moment {
        override val kind get() = "club_card"
        override val label get() = "Club card"
        override val note get() = "The picture has the club's name, what it has read, and books you have in common. It names nobody."
        override val alt get() = "${Words.possessive(club)} club card, on a picture to share"
        override val fileName get() = "${SharePictures.slug(club, "club")}-club-card.png"
        override fun link(website: String) = null
    }

    /** What a club is choosing from or has [upNext], with the link of its [code] that shows the books and lets people join ([live.bookworms.rules.ClubShowing]). */
    @Serializable
    @SerialName("club_showing")
    data class ClubShowing(val clubId: String, val club: String, val upNext: Boolean, val code: String) : Moment {
        override val kind get() = "club_showing"
        override val label get() = "Share as picture"
        override val note get() = "The link shows these books and your club's name to anyone who has it, and lets them join. It never shows members' names, who suggested what, or how the vote is going. A link works for up to 30 days."
        override val alt get() = if (upNext) "What's up next for $club, on a picture to share" else "The books $club is choosing from, on a picture to share"
        override val fileName get() = "${SharePictures.slug(club, "club")}-next-book.png"
        override fun link(website: String) = "$website/join/$code"
    }

    /** What the app wrote about you ([ReaderPortrait]). */
    @Serializable
    @SerialName("portrait")
    data object Portrait : Moment {
        override val kind get() = "portrait"
        override val label get() = "Share as picture"
        override val note get() = "The picture shows your portrait as it reads on your page. It doesn't name you."
        override val alt get() = "Your reader portrait on a picture"
        override val fileName get() = "reader-portrait.png"
    }

    /** How close your ratings and a friend's are (src/domain/reading-match.ts). It leaves the app with their stars on it, so it's only [named] when you say so. */
    @Serializable
    @SerialName("reading_match")
    data class Match(val friendId: String, val named: Boolean = false) : Moment {
        override val kind get() = "reading_match"
        override val label get() = "Reading match"
        override val note get() = if (named) {
            "Shows both your first names and how close your ratings are on books you've both rated, never private ones. Check that your friend is happy to be named."
        } else {
            "Shows how close your ratings are on books you've both rated, never private ones. It says \"Me\" and \"A friend\" unless you show your names."
        }
        override val alt get() = "How well your ratings match your friend's, on a picture to share"
        override val fileName get() = "reading-match.png"
        override val plain get() = copy(named = false)

        companion object {
            /** The switch. */
            const val NAMES = "Show our first names"
        }
    }

    /** The front of your library card. */
    @Serializable
    @SerialName("library_card")
    data class LibraryCard(val username: String, val named: Boolean = true) : Moment {
        override val kind get() = "library_card"
        override val label get() = CardSide.TITLE
        override val note get() = if (named) {
            "The card shows your name, your @handle, your bookplate, your Top 8 and your reader portrait's headline. Switch off your name to share it without."
        } else {
            "The card shows your bookplate, your Top 8 and your reader portrait's headline. It doesn't name you."
        }
        override val alt get() = "Your library card, ${if (named) "with" else "without"} your name, on a picture"
        override val fileName get() = "library-card.png"
        override val plain get() = LibraryCard(username, named = false)
        override fun link(website: String) = if (named) "$website/people/$username" else website
    }

    /** Its back: your latest finishes, stamped in as in an old library's book (src/domain/checkout-card.ts). */
    @Serializable
    @SerialName("checkout_card")
    data class CheckoutCard(val username: String, val named: Boolean = true) : Moment {
        override val kind get() = "checkout_card"
        override val label get() = CardSide.TITLE
        override val note get() = if (named) {
            "The back shows your name, your page's address and your latest finishes, each with its date and your stars. Private books stay off. Switch off your name to share it without."
        } else {
            "The back shows your latest finishes, each with its date and your stars. Private books stay off, and it doesn't name you."
        }
        override val alt get() = "The back of your library card, with your latest finishes stamped in, on a picture to share"
        override val fileName get() = "checkout-card.png"
        override val plain get() = LibraryCard(username, named = false)
        override fun link(website: String) = if (named) "$website/people/$username" else website
    }
}

/** The two sides of your library card. */
enum class CardSide(val label: String) {
    Front("Front"),
    Back("Back");

    fun moment(username: String, named: Boolean): Moment = if (this == Front) Moment.LibraryCard(username, named) else Moment.CheckoutCard(username, named)

    companion object {
        const val TITLE = "Library card"
        const val NAME = "Side of the card"
        const val NAMED = "Show my name"
        const val LINK_PROMPT = "Or send only the link to your page."
        const val LINK = "Share my profile"
    }
}

/** The days with reading and the books finished in some time. */
@Serializable
data class Counted(val activeDays: Int, val booksFinished: Int)

/** Which pictures are worth offering. */
object SharePictures {
    /** A shelf of favorites needs a few to choose from. */
    private const val TOP_SHELF = 3

    /** Before this many, a year in color is mostly blank squares. */
    private const val COLOR_DAYS = 30
    private const val COLOR_BOOKS = 5

    /** What Stats has a button for, but for the month, which has choices of its own. [last] is today. */
    fun offered(today: String, last: DayActivity?, streak: Int, year: Counted, all: Counted): List<Moment> =
        things(last, all.booksFinished).map(Moment::Reading) + listOfNotNull(Moment.Streak(streak).takeIf { streak > 0 }) +
            years(today, year.booksFinished).map(Moment::Year) + inColor(today, year, all).map(Moment::YearColor)

    /** A bookmark once something is read today, a stack once a book is finished, a top shelf once there are a few. */
    fun things(today: DayActivity?, finished: Int): List<ReadingPicture> = listOfNotNull(
        ReadingPicture.Bookmark.takeIf { today != null && today.fills }, ReadingPicture.Stack.takeIf { finished > 0 }, ReadingPicture.TopShelf.takeIf { finished >= TOP_SHELF },
    )

    /** Whether there's anything to print on a bookmark. */
    private val DayActivity.fills get() = pages + listenedPages > 0 || seconds >= 60 || percent >= 1 || (minutes ?: 0) > 0

    /** The year so far, and in January last year too: that's when a year in books gets shared. */
    private fun years(today: String, finished: Int): List<Int> = year(today).let { now -> listOfNotNull((now - 1).takeIf { january(today) }, now.takeIf { finished > 0 }) }

    fun inColor(today: String, year: Counted, all: Counted): List<Int> {
        fun Counted.enough() = activeDays >= COLOR_DAYS || booksFinished >= COLOR_BOOKS
        val now = year(today)
        return listOfNotNull((now - 1).takeIf { january(today) && all.enough() }, now.takeIf { year.enough() })
    }

    private fun year(day: String) = day.take(4).toInt()
    private fun january(day: String) = day.substring(5, 7) == "01"

    private val ODD = Regex("[^A-Za-z0-9_\\s-]")
    private val GAPS = Regex("[\\s_-]+")

    /** "les-miserables", or [or] when nothing of the [text] can be in a file's name. */
    internal fun slug(text: String, or: String): String =
        Normalizer.normalize(text, Normalizer.Form.NFKD).replace(ODD, "").trim().lowercase(Locale.ROOT).replace(GAPS, "-").take(40).trim('-').ifEmpty { or }
}
