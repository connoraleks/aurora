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

    /** First among Discover's genres, after the reader's own. */
    val POPULAR = listOf(
        "fantasy", "science-fiction", "mystery", "thriller", "romance", "literary-fiction",
        "historical-fiction", "horror", "memoir", "history", "science", "young-adult",
    )
    private val bySlug = all.associateBy { it.slug }

    /** The genre comics stand under when nothing says otherwise. */
    private const val COMICS = "graphic-novels"

    fun label(slug: String): String? = bySlug[slug]?.label

    /** The one genre a copy stands under: the reader's own pick, else the catalog's best, else Graphic novels for a comic. */
    fun of(own: String?, subjects: List<String>?, comicKind: String?): String? =
        own?.takeIf { it in bySlug } ?: subjects?.firstOrNull { it in bySlug } ?: comicKind?.let { COMICS }
}
