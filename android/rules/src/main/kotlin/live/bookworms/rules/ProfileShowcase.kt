package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

/** Everything a page can show, in the order a page starts with (PANELS in src/domain/profile-showcase.ts). */
@Serializable
enum class Panel(val key: String, val label: String, /** What it shows, for whoever arranges it. */ val hint: String) {
    @SerialName("theme_book") ThemeBook("theme_book", "Theme book", "The one book that sums you up"),
    @SerialName("top_books") TopBooks("top_books", "Top 8", "Your all-time favorites, in order"),
    @SerialName("favorites") Favorites("favorites", "Favorites", "Authors, series and genres you love"),
    @SerialName("prompts") Prompts("prompts", "Questions", "Your answers to up to three questions"),
    @SerialName("reading") Reading("reading", "Reading stats", "This year, your streak and your goal"),
    @SerialName("portrait") Portrait("portrait", "Reader portrait", "What your reading says about you, written by the app"),
    @SerialName("achievements") Achievements("achievements", "Achievements", "Stamps you've earned, pinned ones first"),
    @SerialName("review") Review("review", "Featured review", "One review you're proud of"),
    @SerialName("shelf") Shelf("shelf", "Featured shelf", "One of your shelves, covers out"),
    @SerialName("bookcase") Bookcase("bookcase", "Bookcase", "Everything in your library"),
    @SerialName("quotes") Quotes("quotes", "Quotes", "Lines you saved, pinned ones first"),
    @SerialName("guestbook") Guestbook("guestbook", "Guestbook", "Notes from friends"),
}

/** How somebody arranged their page: every panel in their [order], and those they've [hidden]. */
@Serializable
data class PagePanels(val order: List<Panel> = Panel.entries, val hidden: List<Panel> = emptyList()) {
    /** Those the page shows, top to bottom. */
    val visible: List<Panel> get() = order - hidden.toSet()

    /** The order and the hidden ones as they're kept: nothing for the usual order. */
    val stored: Pair<List<String>, List<String>> get() = (if (order == Panel.entries) emptyList() else order.map { it.key }) to order.filter { it in hidden }.map { it.key }

    fun showing(panel: Panel, on: Boolean): PagePanels = copy(hidden = if (on) hidden - panel else hidden - panel + panel)

    companion object {
        /** From what's stored. A panel its owner never placed comes right after the one it usually follows, and the usual first one goes last. */
        fun of(order: List<String>, hidden: List<String>): PagePanels {
            val placed = known(order).toMutableList()
            for ((i, panel) in Panel.entries.withIndex()) {
                if (panel in placed) continue
                // By now every one before it in the usual order is on the page.
                if (i == 0) placed += panel else placed.add(placed.indexOf(Panel.entries[i - 1]) + 1, panel)
            }
            return PagePanels(placed, known(hidden))
        }

        private fun known(keys: List<String>) = keys.mapNotNull { key -> Panel.entries.find { it.key == key } }.distinct()
    }
}

/** A question somebody can answer on their page (PROMPTS in src/domain/profile-showcase.ts). */
@Serializable
enum class Prompt(val key: String, val label: String) {
    @SerialName("comfort_read") ComfortRead("comfort_read", "My comfort read"),
    @SerialName("gift") Gift("gift", "The book I give everyone"),
    @SerialName("changed_me") ChangedMe("changed_me", "A book that changed my mind"),
    @SerialName("hot_take") HotTake("hot_take", "My bookish hot take"),
    @SerialName("underrated") Underrated("underrated", "Most underrated book"),
    @SerialName("reread") Reread("reread", "I could reread forever"),
    @SerialName("cried") Cried("cried", "Last book that made me cry"),
    @SerialName("up_late") UpLate("up_late", "Kept me up past midnight"),
    @SerialName("character") Character("character", "A character I'd befriend"),
    @SerialName("where") Where("where", "Where I read best"),
    @SerialName("snack") Snack("snack", "My reading snack"),
    @SerialName("next") Next("next", "Next on my list"),
}

@Serializable
data class PromptAnswer(val prompt: Prompt, val answer: String)

/** The authors and series somebody loves, as they wrote them. */
@Serializable
data class Favorites(val authors: List<String> = emptyList(), val series: List<String> = emptyList())

/** One review its owner is proud of. [rating] is in half stars, 1 to 10. */
@Serializable
data class FeaturedReview(val book: SpaceBook, val rating: Int?, val review: String, val spoilers: Boolean)

/** One shelf of theirs, with its first [books] of [count]. */
@Serializable
data class FeaturedShelf(val id: String, val name: String, val description: String?, val count: Int, val books: List<SpaceBook>)

/** A review as the page shows it. [cut]: there's more on the book's page. */
@Serializable
data class Excerpt(val text: String, val cut: Boolean)

/** What stands on somebody's page (src/domain/profile-showcase.ts). */
object ProfileShowcase {
    const val MOST_FAVORITES = 5
    const val LONGEST_NAME = 60
    const val MOST_ANSWERS = 3
    const val LONGEST_ANSWER = 140
    private const val MOST_SUGGESTED = 6
    private const val EXCERPT = 600

    /** One of each, however it's written, and no more than fit. */
    fun cleanNames(names: List<String>): List<String> = names.map { Words.oneLine(it).take(LONGEST_NAME).trim() }.filter(String::isNotEmpty).distinctBy(String::lowercase).take(MOST_FAVORITES)

    /** The names that come up most among [all] in your library, but for those [chosen] already. */
    fun suggested(all: List<String>, chosen: List<String>): List<String> {
        val taken = chosen.mapTo(HashSet(), String::lowercase)
        return all.map(Words::oneLine).filter { it.isNotEmpty() && it.length <= LONGEST_NAME && it.lowercase() !in taken }.groupBy(String::lowercase).values
            .sortedByDescending { it.size }.take(MOST_SUGGESTED).map { it.first() }
    }

    /** One line to each question, and none without words. */
    fun cleanAnswers(answers: List<PromptAnswer>): List<PromptAnswer> = answers.map { it.copy(answer = Words.oneLine(it.answer).take(LONGEST_ANSWER).trim()) }.filter { it.answer.isNotEmpty() }.distinctBy(PromptAnswer::prompt).take(MOST_ANSWERS)

    fun excerpt(review: String, most: Int = EXCERPT): Excerpt {
        val text = review.trim()
        if (text.length <= most) return Excerpt(text, false)
        val head = text.take(most)
        val space = head.lastIndexOf(' ')
        return Excerpt("${(if (space > most * 0.6) head.take(space) else head).trimEnd()}…", true)
    }

    fun answers(stored: JsonElement?): List<PromptAnswer> = cleanAnswers(
        stored.items.mapNotNull { item -> Prompt.entries.find { it.key == item.parts?.get("key").text }?.let { PromptAnswer(it, item.parts?.get("answer").text.orEmpty()) } },
    )

    internal fun review(stored: JsonElement?): FeaturedReview? {
        val book = SpaceBook.of(stored) ?: return null
        val words = stored.parts?.get("review").text?.takeIf(String::isNotBlank) ?: return null
        return FeaturedReview(book, stored.parts?.get("rating").number?.toInt(), words, stored.parts?.get("has_spoilers").yes)
    }

    internal fun shelf(stored: JsonElement?): FeaturedShelf? = stored.parts?.run {
        val books = SpaceBook.all(get("books"))
        FeaturedShelf(get("id").text ?: return null, get("name").text ?: return null, get("description").text?.ifEmpty { null }, maxOf(books.size, get("count").number?.toInt() ?: 0), books)
    }
}
