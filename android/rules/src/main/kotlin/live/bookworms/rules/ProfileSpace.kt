package live.bookworms.rules

import java.time.DateTimeException
import java.time.Duration
import java.time.Instant
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

/** A book on somebody's page. */
@Serializable
data class SpaceBook(val id: String, val title: String, val authors: List<String> = emptyList(), val coverUrl: String? = null) {
    companion object {
        fun of(stored: JsonElement?): SpaceBook? = stored.parts?.run {
            SpaceBook(get("id").text ?: return null, get("title").text ?: return null, get("authors").items.mapNotNull { it.text }, get("cover_url").text)
        }

        fun all(stored: JsonElement?): List<SpaceBook> = stored.items.mapNotNull(::of)
    }
}

/** The line under a name, like an away message. [setAt] is as the database writes it. */
@Serializable
data class PageStatus(val text: String, val setAt: String, val pinned: Boolean) {
    /** "Set 3 days ago". Null when it isn't known. */
    fun age(now: Instant): String? {
        if (pinned) return "Pinned"
        val set = try {
            Days.instant(setAt)
        } catch (_: DateTimeException) {
            return null
        }
        return when (val days = Duration.between(set, now).toDays()) {
            in Long.MIN_VALUE..0 -> "Set today"
            1L -> "Set yesterday"
            else -> "Set $days days ago"
        }
    }
}

/** The one book that sums somebody up, and why. */
@Serializable
data class ThemeBook(val book: SpaceBook, val note: String?)

/** What somebody put on their page, as far as you may see it (src/domain/profile-space.ts). */
@Serializable
data class ProfileSpace(
    val status: PageStatus? = null,
    val theme: PageTheme = PageTheme(),
    /** Whether you may see their books. */
    val showsBooks: Boolean = false,
    /** Their Top 8, the best first. */
    val topBooks: List<SpaceBook> = emptyList(),
    val themeBook: ThemeBook? = null,
    val panels: PagePanels = PagePanels(),
    val favorites: Favorites = Favorites(),
    val prompts: List<PromptAnswer> = emptyList(),
    val review: FeaturedReview? = null,
    val shelf: FeaturedShelf? = null,
) {
    /** The books a page glows with, the one that leads first. None in the app's own look. */
    val glow: List<SpaceBook>
        get() {
            if (theme.backdrop == "glow") return emptyList()
            val lead = themeBook?.book ?: topBooks.firstOrNull() ?: return emptyList()
            return listOf(lead) + topBooks.filter { it.id != lead.id }
        }

    companion object {
        /** From what profile_space() answers, which is nothing across a block. */
        fun of(stored: JsonElement?): ProfileSpace {
            val space = stored.parts ?: return ProfileSpace()
            val theme = space["theme"].parts.orEmpty()
            val panels = space["panels"].parts.orEmpty()
            val favorites = space["favorites"].parts.orEmpty()
            return ProfileSpace(
                status = space["status"].parts?.let { status -> status["text"].text?.let { PageStatus(it, status["set_at"].text.orEmpty(), status["pinned"].yes) } },
                theme = PageTheme.parse(
                    theme["backdrop"].text, theme["accent"].text, theme["font"].text, theme["accent_color"].text, theme["backdrop_color"].text, theme["card_style"].text, theme["card_color"].text,
                ),
                showsBooks = space["shows_books"].yes,
                topBooks = SpaceBook.all(space["top_books"]),
                themeBook = SpaceBook.of(space["theme_book"])?.let { ThemeBook(it, space["theme_book"].parts?.get("note").text?.ifEmpty { null }) },
                panels = PagePanels.of(panels["order"].names(), panels["hidden"].names()),
                favorites = Favorites(ProfileShowcase.cleanNames(favorites["authors"].names()), ProfileShowcase.cleanNames(favorites["series"].names())),
                prompts = ProfileShowcase.answers(space["prompts"]),
                review = ProfileShowcase.review(space["featured_review"]),
                shelf = ProfileShowcase.shelf(space["featured_shelf"]),
            )
        }

        private fun JsonElement?.names(): List<String> = items.mapNotNull { it.text }
    }
}
