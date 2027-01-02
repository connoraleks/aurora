package live.bookworms.rules

import kotlinx.serialization.Serializable

/** How to send a friend a book they want. The website writes the words (src/domain/give-a-book.ts). */
@Serializable
data class BookGift(val choices: List<Choice> = emptyList(), val footnote: String = "") {
    @Serializable
    data class Choice(val id: String, val kind: String, val store: String, /** One or two letters for the store's tile. */ val monogram: String, val detail: String = "", val url: String) {
        /** "Print book · Bookshop.org" */
        val title: String get() = "$kind · $store"
    }

    /** What this app may lead to, which is [PrintShop]'s pages. Null when that's nothing. */
    fun shown(): BookGift? = choices.filter { PrintShop.isPage(it.url) }.takeIf { it.isNotEmpty() }?.let { copy(choices = it) }
}

object GiveABook {
    /** Whether a friend's book gets "Give to …": one they want to read. No store here has comics. */
    fun canGive(status: String, comicKind: String?): Boolean = status == "want_to_read" && comicKind == null
}
