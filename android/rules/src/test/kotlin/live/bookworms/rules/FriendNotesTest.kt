package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

/** Recommending a book, and notes that wait at a spot in one, as the website says it. */
class FriendNotesTest {
    @Test fun `where a note is`() = replay<Double, String>("note-spots") { FriendNotes.spot(it) }

    @Test fun `when it opens`() = replay<Double, String>("note-waits") { FriendNotes.waiting(it) }

    @Serializable
    private data class Note(val kind: String, val percent: Double?, @SerialName("reached_at") val reachedAt: String?, val outcome: String?)

    @Serializable
    private data class Sent(val note: Note, val name: String)

    @Test fun `what became of it`() = replay<Sent, String>("note-sent") { (note, name) -> FriendNotes.sent(NoteKind.of(note.kind)!!, note.percent, note.reachedAt != null, note.outcome == "added", name) }

    @Serializable
    private data class Row(val waiting: Int, val received: Int, val sent: Int)

    @Test fun `all of them in a word`() = replay<Row, String>("note-row") { FriendNotes.value(it.waiting, it.received, it.sent) }

    @Test fun `why one didn't go`() = replay<String, String>("note-errors") { FriendNotes.says(it) }

    // The website's says "Recommend or read together", which comes with buddy reads.
    @Test fun `with none the row says what can be done`() = assertEquals("Recommend or leave a note", FriendNotes.value(0, 0, 0))

    @Test fun `how many got it`() {
        assertEquals("Recommended to 1 friend.", FriendNotes.told(NoteKind.Recommend, 1))
        assertEquals("Recommended to 4 friends.", FriendNotes.told(NoteKind.Recommend, 4))
        assertEquals("Note left for 1 friend. They'll see it when they get there.", FriendNotes.told(NoteKind.Spot, 1))
        assertEquals("Note left for 3 friends. They'll see it when they get there.", FriendNotes.told(NoteKind.Spot, 3))
    }

    @Test fun `a kind nobody here knows is none`() = assertEquals(null, NoteKind.of("poke"))
}
