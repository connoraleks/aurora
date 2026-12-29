package live.bookworms.app.shell

import androidx.navigation3.runtime.NavKey
import live.bookworms.app.shell.Tab.Home
import live.bookworms.app.shell.Tab.Library
import live.bookworms.app.shell.Tab.Search
import live.bookworms.app.shell.Tab.Social
import live.bookworms.app.shell.Tab.You
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

private data class Book(val title: String) : NavKey

@RunWith(RobolectricTestRunner::class)
class PlacesTest {
    private val places = Places().apply { restore("ana") }
    private fun first(tab: Tab) = listOf<NavKey>(FirstPage(tab))

    @Test fun `it opens on Home, every tab on its first page`() {
        assertEquals(Home, places.tab)
        for (tab in Tab.entries) assertEquals(first(tab), places.stack(tab).toList())
    }

    @Test fun `each tab keeps its own pages`() {
        places.select(Library)
        places.stack(Library) += Book("Piranesi")
        places.select(Social)
        assertEquals(first(Social), places.stack(Social).toList())
        places.select(Library)
        assertEquals(first(Library) + Book("Piranesi"), places.stack(Library).toList())
    }

    @Test fun `tapping the open tab goes to its first page`() {
        places.select(Library)
        places.stack(Library) += listOf(Book("Piranesi"), Book("Babel"))
        places.select(Library)
        assertEquals(first(Library), places.stack(Library).toList())
        assertEquals(Library, places.tab)
    }

    @Test fun `and from its first page to the top of it`() {
        places.select(Library)
        assertEquals(0, places.toTop)
        places.select(Library)
        assertEquals(1, places.toTop)
        places.stack(Library) += Book("Piranesi")
        places.select(Library)
        assertEquals(1, places.toTop)
    }

    @Test fun `Back closes the top page, then goes to Home, then leaves the app`() {
        places.select(Library)
        places.stack(Library) += Book("Piranesi")
        assertTrue(places.back())
        assertEquals(Library to first(Library), places.tab to places.stack(Library).toList())
        assertTrue(places.back())
        assertEquals(Home, places.tab)
        assertFalse(places.back())
    }

    @Test fun `on Home, Back closes Home's pages`() {
        places.stack(Home) += Book("Piranesi")
        assertTrue(places.back())
        assertEquals(first(Home), places.stack(Home).toList())
    }

    // After the phone closed the app

    private fun reopened() = Places.of(places.save())

    @Test fun `the tab comes back for the same account`() {
        places.select(You)
        assertEquals(You, reopened().apply { restore("ana") }.tab)
    }

    @Test fun `but not for another one`() {
        places.select(You)
        assertEquals(Home, reopened().apply { restore("ben") }.tab)
    }

    @Test fun `nor after signing out`() {
        places.select(Search)
        places.stack(Search) += Book("Piranesi")
        places.forget()
        assertEquals(Home to first(Search), places.tab to places.stack(Search).toList())
        assertEquals(Home, reopened().apply { restore("ana") }.tab)
    }

    @Test fun `signing in again while the app is open doesn't move you`() {
        places.select(Social)
        places.restore("ana")
        assertEquals(Social, places.tab)
        places.restore("ben")
        assertEquals(Home, places.tab)
    }

    @Test fun `nothing saved, or a tab that is gone, is Home`() {
        assertEquals(Home, Places.of(null).tab)
        val saved = places.save().apply { putString("tab", "Clubs") }
        assertEquals(Home, Places.of(saved).apply { restore("ana") }.tab)
    }
}
