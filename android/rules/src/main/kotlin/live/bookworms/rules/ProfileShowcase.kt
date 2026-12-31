package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

/** Everything a page can show, in the order a page starts with (PANELS in src/domain/profile-showcase.ts). */
@Serializable
enum class Panel(val key: String) {
    @SerialName("theme_book") ThemeBook("theme_book"),
    @SerialName("top_books") TopBooks("top_books"),
    @SerialName("favorites") Favorites("favorites"),
    @SerialName("prompts") Prompts("prompts"),
    @SerialName("reading") Reading("reading"),
    @SerialName("portrait") Portrait("portrait"),
    @SerialName("achievements") Achievements("achievements"),
    @SerialName("review") Review("review"),
    @SerialName("shelf") Shelf("shelf"),
    @SerialName("bookcase") Bookcase("bookcase"),
    @SerialName("quotes") Quotes("quotes"),
    @SerialName("guestbook") Guestbook("guestbook"),
}

/** How somebody arranged their page: every panel in their [order], and those they've [hidden]. */
@Serializable
data class PagePanels(val order: List<Panel> = Panel.entries, val hidden: List<Panel> = emptyList()) {
    /** Those the page shows, top to bottom. */
    val visible: List<Panel> get() = order - hidden.toSet()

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
    private const val MOST_ANSWERS = 3
    private const val LONGEST_ANSWER = 140
    private const val EXCERPT = 600

    /** One of each, however it's written, and no more than fit. */
    fun cleanNames(names: List<String>): List<String> = names.map { Words.oneLine(it).take(LONGEST_NAME).trim() }.filter(String::isNotEmpty).distinctBy(String::lowercase).take(MOST_FAVORITES)

    fun excerpt(review: String): Excerpt {
        val text = review.trim()
        if (text.length <= EXCERPT) return Excerpt(text, false)
        val head = text.take(EXCERPT)
        val space = head.lastIndexOf(' ')
        return Excerpt("${(if (space > EXCERPT * 0.6) head.take(space) else head).trimEnd()}…", true)
    }

    internal fun answers(stored: JsonElement?): List<PromptAnswer> = stored.items.mapNotNull { item ->
        val prompt = Prompt.entries.find { it.key == item.parts?.get("key").text } ?: return@mapNotNull null
        val answer = item.parts?.get("answer").text?.let { Words.oneLine(it).take(LONGEST_ANSWER).trim() }
        if (answer.isNullOrEmpty()) null else PromptAnswer(prompt, answer)
    }.distinctBy(PromptAnswer::prompt).take(MOST_ANSWERS)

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
