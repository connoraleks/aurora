package live.bookworms.rules

data class Genre(val slug: String, val label: String)

/** The short, fixed list of genres (src/domain/genres.ts; the database allows the same ones). */
object Genres {
    val all = listOf(
        Genre("fantasy", "Fantasy"),
        Genre("science-fiction", "Science fiction"),
        Genre("dystopian", "Dystopian"),
        Genre("romance", "Romance"),
        Genre("mystery", "Mystery"),
        Genre("thriller", "Thriller"),
        Genre("horror", "Horror"),
        Genre("historical-fiction", "Historical fiction"),
        Genre("literary-fiction", "Literary fiction"),
        Genre("classics", "Classics"),
        Genre("adventure", "Adventure"),
        Genre("young-adult", "Young adult"),
        Genre("children", "Children's"),
        Genre("graphic-novels", "Graphic novels"),
        Genre("short-stories", "Short stories"),
        Genre("poetry", "Poetry"),
        Genre("humor", "Humor"),
        Genre("biography", "Biography"),
        Genre("memoir", "Memoir"),
        Genre("history", "History"),
        Genre("true-crime", "True crime"),
        Genre("science", "Science"),
        Genre("psychology", "Psychology"),
        Genre("philosophy", "Philosophy"),
        Genre("self-help", "Self-help"),
        Genre("business", "Business"),
        Genre("politics", "Politics"),
        Genre("religion", "Religion"),
        Genre("nature", "Nature"),
        Genre("travel", "Travel"),
        Genre("cooking", "Cooking"),
        Genre("plays", "Plays"),
    )
    private val bySlug = all.associateBy { it.slug }

    /** The genre comics stand under when nothing says otherwise. */
    private const val COMICS = "graphic-novels"

    fun label(slug: String): String? = bySlug[slug]?.label

    /** The one genre a copy stands under: the reader's own pick, else the catalog's best, else Graphic novels for a comic. */
    fun of(own: String?, subjects: List<String>?, comicKind: String?): String? =
        own?.takeIf { it in bySlug } ?: subjects?.firstOrNull { it in bySlug } ?: comicKind?.let { COMICS }
}

/** Kinds of comic (src/domain/comics.ts). */
object Comics {
    const val ISSUE = "issue"
    private val labels = linkedMapOf(
        ISSUE to "Single issue",
        "collected" to "Collected edition",
        "graphic_novel" to "Graphic novel",
        "manga" to "Manga volume",
    )
    val KINDS = labels.keys.toList()

    fun kindLabel(kind: String?): String? = labels[kind]

    /** Under a collected edition: how much of it you read as single issues. */
    fun collectsReadLine(read: Int, total: Int): String? = when {
        read <= 0 || total <= 0 -> null
        read < total -> "You've read $read of these $total as single issues."
        total == 1 -> "You've read this one as a single issue."
        else -> "You've read all $total of these as single issues."
    }
}
