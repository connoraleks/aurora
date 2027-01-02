package live.bookworms.rules

import kotlinx.serialization.Serializable

private const val APPLE = "apple_books"
private const val PRINT = "print"

/**
 * Where a book can be had. The website writes the whole card (src/domain/get-a-copy.ts), so stores
 * and words change without a new app. The app only decides what it may show.
 */
@Serializable
data class GetACopy(
    val note: Note? = null,
    val groups: List<Group> = emptyList(),
    /** There's a free ebook, so the shops stay behind "Buy another edition". */
    val foldPurchases: Boolean = false,
) {
    /** Green for a copy that opens in the app, amber for "check first", gray for a plain fact. */
    enum class Tone {
        Good, Warn, Plain;

        companion object {
            /** What a newer website might say promises nothing. */
            fun of(name: String?): Tone = when (name) {
                "good" -> Good
                "warn" -> Warn
                else -> Plain
            }
        }
    }

    /** [purchase] is about buying. Left out, it hides with the shops. */
    @Serializable
    data class Note(val tone: String = "", val lead: String? = null, val text: String, val purchase: Boolean = true) {
        val look: Tone get() = Tone.of(tone)
    }

    @Serializable
    data class Link(
        val id: String,
        val name: String,
        /** One or two letters for the store's tile. No store's logo is used. */
        val monogram: String,
        val detail: String = "",
        val url: String,
        val tagLabel: String,
        val tagTone: String? = null,
    ) {
        val look: Tone get() = Tone.of(tagTone)
    }

    @Serializable
    data class Group(
        val key: String,
        val title: String,
        /** The links lead to a shop. */
        val purchase: Boolean = true,
        val note: Note? = null,
        val links: List<Link> = emptyList(),
        /** Said under this group alone. */
        val footnote: String? = null,
    ) {
        /** Libby and hoopla. */
        val isLibrary: Boolean get() = key == "library"

        /** The printed book, at [PrintShop]. */
        val isPrint: Boolean get() = key == PRINT
    }

    val open: List<Group> get() = groups.filter { !it.purchase }
    val shopGroups: List<Group> get() = groups.filter { it.purchase }
    val shopCount: Int get() = shopGroups.sumOf { it.links.size }

    /**
     * What this app may show. Without [shops], they go and so does anything said about buying; with
     * [print] the printed book stays all the same. Only web links stay, and none to Apple's own
     * store, whose books don't open on Android. Null when nothing is left.
     */
    fun shown(shops: Boolean, print: Boolean = false): GetACopy? {
        val kept = groups.filter { if (it.isPrint) print else shops || !it.purchase }
            .map { group ->
                group.copy(
                    note = group.note?.takeIf { shops || !it.purchase },
                    links = group.links.filter { if (group.isPrint) PrintShop.isPage(it.url) else it.id != APPLE && it.url.startsWith("https://") },
                )
            }
            .filter { it.links.isNotEmpty() }
        return if (kept.isEmpty()) null else GetACopy(note?.takeIf { shops || !it.purchase }, kept, foldPurchases && shops)
    }
}
