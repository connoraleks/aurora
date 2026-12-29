package live.bookworms.app.library

import live.bookworms.app.data.ShelfRow

internal fun row(
    title: String, status: String = "reading", percent: Double = 0.0, author: String? = "Ana Writer", rating: Int? = null, cover: String? = null,
    finished: String? = null, updated: String = "2026-12-01T10:00:00Z", id: String = title,
) = ShelfRow(id, status, percent, updated, finished, rating, null, ShelfRow.Book("book-$id", title, listOfNotNull(author), cover))
