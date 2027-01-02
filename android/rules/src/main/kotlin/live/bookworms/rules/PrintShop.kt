package live.bookworms.rules

/**
 * The one shop the app leads to: a printed book at Bookshop.org. Google Play's payments policy
 * leaves things that are posted to you alone (read on 2026-12-30), and doesn't settle shops for
 * ebooks and audiobooks. The website picks the edition (src/domain/print-edition.ts).
 */
object PrintShop {
    private val PAGE = Regex("https://bookshop\\.org/(book|a/\\d{1,10})/97[89]\\d{10}")

    /** Whether to ask for it on a phone set to [country]. Bookshop.org posts within the US. */
    fun sellsIn(country: String): Boolean = country == "US"

    /** One edition's own page there. Anything else the website might send, a search too, isn't shown. */
    fun isPage(url: String): Boolean = PAGE.matches(url)
}
