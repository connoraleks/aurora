package live.bookworms.rules

/** The switch that opens your page to people without an account, on your library card and in Settings (src/domain/public-page.ts). */
object PublicPageWords {
    const val SWITCH = "Let anyone open my page"
    private const val OPENS =
        "People without an account can open your page from its link. They see your name, photo, bookplate, Top 8, what you're reading and your latest books with your ratings. They never see private books, reviews, quotes, dates or friends."
    private const val ONLY_ME = "Your reading is set to Only me, so your page stays closed to everyone else."

    /** What it does, or why it can't do it now. */
    fun hint(sees: WhoSees): String = if (sees == WhoSees.OnlyMe) ONLY_ME else OPENS
}
