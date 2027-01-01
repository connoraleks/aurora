package live.bookworms.app.clubs

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.hasText
import live.bookworms.app.data.ME
import live.bookworms.app.design.LocalShelfLook
import live.bookworms.rules.ShelfLook
import org.junit.Assert.assertFalse

/** Tidewater's library. */
abstract class OnLibrary : OnTide() {
    protected val model by lazy { ClubLibraryModel(service, club, store, "tide", ME, notes) }

    /** [look] is your own bookcase's. */
    protected fun open(look: ShelfLook = ShelfLook(), prepare: () -> Unit = {}) {
        service.withLibrary()
        prepare()
        later { yourClubs.load() }
        inRoom { CompositionLocalProvider(LocalShelfLook provides look) { LibraryPage(model, club, yourBooks, ME, clubDoors, { time }) { opened += "back" } } }
        appears("Club library")
    }

    /** On no sheet, and nowhere on what's laid out of the page. */
    protected fun without(words: String) = assertFalse(words, has(hasText(words)))
}
