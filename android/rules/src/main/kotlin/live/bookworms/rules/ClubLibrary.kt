package live.bookworms.rules

/**
 * What a club's library says about its books (src/domain/club-library.ts): the ones it's reading, and free ones
 * anyone in it can open. The club never learns which books you have: a label about your copy is worked out for you alone.
 */
object ClubLibrary {
    /** What a free book can be had as. */
    data class Editions(val ebook: Boolean, val audiobook: Boolean) {
        val text: String get() = if (ebook && audiobook) "Ebook and audiobook" else if (audiobook) "Audiobook" else "Ebook"

        /** On the shelf's edge. */
        val openText: String get() = if (ebook && audiobook) "Read or listen" else if (audiobook) "Listen" else "Read"
    }

    /** Somebody's copy of a book in the library, as far as you may see it. [rating] is 1 to 10, in half stars. */
    data class Copy(val userId: String, val bookId: String, val status: String, val percent: Double, val rating: Int?)

    const val FREE_NOTE = "Out of copyright in the US. If you live somewhere else, check your country's rules."
    const val ADD_NOTE = "Any member can add one. Only books that are out of copyright in the US show up here, because everyone in the club can open them."

    /** Your place in a book comes first on its label, wherever it stands: your bar, then your stars. */
    private fun yours(copy: Copy?): SecondLine? = when (copy?.status) {
        "reading" -> SecondLine.Progress(copy.percent)
        "finished" -> copy.rating?.let { SecondLine.Stars(it) } ?: SecondLine.Text("You finished it")
        "did_not_finish" -> SecondLine.Text("You put it down")
        else -> null
    }

    private fun label(title: String, mine: Copy?, other: String) = ShelfLabel(null, title, yours(mine) ?: SecondLine.Text(other), null)

    /** A book the club is reading. */
    fun clubReadLabel(title: String, mine: Copy?): ShelfLabel = label(title, mine, "Get a copy")

    /** A free book: your place, else who in the club is reading it, else how it opens. */
    fun freeBookLabel(title: String, mine: Copy?, readers: List<String>, editions: Editions): ShelfLabel = label(
        title,
        mine,
        when (readers.size) {
            0 -> editions.openText
            1 -> "${Words.firstName(readers.single())} is reading"
            else -> "${readers.size} reading it"
        },
    )

    /** Everyone with a place in this book, furthest first. */
    fun places(bookId: String, copies: List<Copy>): List<Copy> = copies
        .filter { it.bookId == bookId && (it.status == "reading" || it.status == "finished") }
        .sortedByDescending { if (it.status == "finished") 101.0 else it.percent }

    fun placeText(copy: Copy): String = if (copy.status == "finished") "Finished" else Percent.text(copy.percent)

    /** Beside the author; null when you haven't started. */
    fun yourPlaceText(copy: Copy?): String? = when (copy?.status) {
        "reading" -> "You're at ${Percent.text(copy.percent)}"
        "finished" -> "You finished it"
        else -> null
    }

    /** Where its free editions are (src/domain/get-a-copy.ts). */
    fun standardEbooksPage(id: String): String = "https://standardebooks.org/ebooks/$id"
    fun librivoxPage(id: String): String = "https://librivox.org/$id"
}
