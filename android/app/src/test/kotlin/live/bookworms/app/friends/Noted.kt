package live.bookworms.app.friends

import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.FriendNote
import live.bookworms.app.data.WaitingNote
import live.bookworms.rules.NoteKind
import live.bookworms.rules.SpaceBook

val ROADS = SpaceBook("salt", "The Salt Road", listOf("Ines Duarte"))
val EMMAS = SpaceBook("emma", "Emma", listOf("Jane Austen"))

/** One that somebody sent you, or that you sent them ([mine]). */
fun FakeBackend.noteOf(id: String, who: String, kind: NoteKind = NoteKind.Recommend, words: String? = null, percent: Double? = null, book: SpaceBook = ROADS, mine: Boolean = false, hoursAgo: Long = 5, reached: Boolean = false, added: Boolean = false) =
    FriendNote(id, kind, percent, words, before(hoursAgo * 60), before(hoursAgo * 30).takeIf { reached }, added, if (mine) you else somebody(who), if (mine) somebody(who) else you, book)

/** Ana recommends Emma and has one waiting in The Salt Road, where you've got to Leo's. You recommended the road to her and left Leo one further on. */
fun FakeBackend.withNotes() = apply {
    withPeople()
    itIs = NOON
    notesToYou = listOf(
        noteOf("n-rec", "ana", words = "This is so you. Trust me.", book = EMMAS),
        noteOf("n-read", "leo", NoteKind.Spot, "That storm!", 20.0, reached = true, hoursAgo = 30),
    )
    notesAhead = listOf(WaitingNote("n-wait", before(200), 62.5, ROADS, somebody("ana")))
    notesByYou = listOf(noteOf("n-mine", "leo", NoteKind.Spot, "Wait for the letter.", 80.0, mine = true), noteOf("n-told", "ana", mine = true, hoursAgo = 50, added = true))
}
