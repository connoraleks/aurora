package live.bookworms.app.friends

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import live.bookworms.app.book.SavedQuotes
import live.bookworms.app.data.Backend
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel

/** What's done to the lines on a page. Each book's go the way they do on that book's page. */
class QuotesOnPage(private val backend: Backend, private val shelf: ShelfModel, internal val notes: Notes) : ViewModel() {
    private val books = mutableMapOf<String, SavedQuotes>()

    /** Those of one book, asked for the first time something is done to one. */
    internal fun of(bookId: String): SavedQuotes = books.getOrPut(bookId) { SavedQuotes(backend, shelf, bookId, viewModelScope, notes) }

    internal suspend fun chapters(bookId: String) = backend.chapters(bookId)
}
