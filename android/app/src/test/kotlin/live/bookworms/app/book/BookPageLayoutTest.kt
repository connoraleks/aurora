package live.bookworms.app.book

import androidx.compose.ui.unit.dp
import live.bookworms.app.book.BookPageLayout.SideBySide
import live.bookworms.app.book.BookPageLayout.SideBySideTwoCards
import live.bookworms.app.book.BookPageLayout.Single
import live.bookworms.app.book.BookPageLayout.TwoCards
import org.junit.Assert.assertEquals
import org.junit.Test

/** BookPageTests.swift, with the same numbers. */
class BookPageLayoutTest {
    @Test fun `one column, two cards, or beside each other, by the page's width`() {
        for ((width, layout) in mapOf(382 to Single, 599 to Single, 600 to TwoCards, 669 to TwoCards, 840 to SideBySide, 867 to SideBySide, 1150 to SideBySideTwoCards, 1366 to SideBySideTwoCards)) {
            assertEquals("$width", layout, BookPageLayout.of(width.dp, largeText = false))
        }
    }

    @Test fun `large text keeps the heading on top and the cards wide`() {
        for ((width, layout) in mapOf(382 to Single, 912 to Single, 1149 to Single, 1229 to TwoCards)) {
            assertEquals("$width", layout, BookPageLayout.of(width.dp, largeText = true))
        }
    }
}
