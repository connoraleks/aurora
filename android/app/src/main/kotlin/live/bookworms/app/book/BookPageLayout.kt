package live.bookworms.app.book

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** How a book's page is arranged at a width, its margins included (BookPageLayout on the iPhone). */
enum class BookPageLayout {
    Single,

    /** The heading on top, and two columns of cards under it. */
    TwoCards,

    /** The heading and where you are at the start, the cards beside them. */
    SideBySide,
    SideBySideTwoCards;

    companion object {
        /** With [largeText] a narrow column would hold a word or two a line. */
        fun of(width: Dp, largeText: Boolean): BookPageLayout = when {
            largeText -> if (width >= 1150.dp) TwoCards else Single
            width >= 1150.dp -> SideBySideTwoCards
            width >= 840.dp -> SideBySide
            width >= 600.dp -> TwoCards
            else -> Single
        }
    }
}
