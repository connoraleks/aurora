package live.bookworms.rules

/** The steps of Make it yours, a walkthrough of the ways to make the app yours (MakeItYoursStep on the iPhone, without its app icon and widgets). */
enum class MakeItYoursStep(val title: String, val detail: String) {
    Genres("What do you like to read?", "Your favorites show on your page, and Discover looks for more like them."),
    Books("Pick your favorite books", "Up to eight, for your page's Top 8. They don't go in your Library, so add what you've read there whenever you like."),
    Theme("Pick a theme", "It colors the whole app, and friends see it on your page."),
    Picture("Choose your picture", "Friends and clubs see it beside your name."),
    Bookcase("Set up your bookcase", "Your Library stands on these shelves, and friends see them on your page."),
    More("More to make yours", "Open any of these now. This walkthrough stays in Settings, under Appearance.");

    companion object {
        /** Above the first step when it opened by itself. */
        const val INTRO = "A few quick ways to make Book Worms yours. Close this any time. It stays in Settings, under Appearance."

        /** The same at the largest text sizes, where the whole of it would push the first step off the screen. */
        const val INTRO_SHORT = "A few quick ways to make Book Worms yours. Close this any time."

        /** Under "Pick a theme" when the app doesn't wear it. */
        const val THEME_ON_PAGE_ONLY = "Friends see it on your page. Your own app stays as it is: “Use these colors across the app” is off."
    }
}
