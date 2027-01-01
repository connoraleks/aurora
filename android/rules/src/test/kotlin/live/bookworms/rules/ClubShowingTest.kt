package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Test

/** What a club shows people who aren't in it, as the website has it. */
class ClubShowingTest {
    @Serializable
    private data class Shown(
        val round: String?, val total: Int, val books: List<One>, val heading: String, val line: String, val join: String, val open: String, val rest: String?, val path: String, val vote: Boolean, val next: Boolean,
    ) {
        @Serializable
        data class One(val id: String, val title: String, val authors: List<String>, val cover: String?, val facts: String)
    }

    @Test fun `what's up for vote or next, and what joining lets you do`() = replay<JsonElement?, Shown?>("club-showing") { stored ->
        ClubShowing.of(stored)?.run {
            Shown(
                round, total, books.map { Shown.One(it.book.id, it.book.title, it.book.authors, it.book.coverUrl, it.facts) }, heading("Tidewater"), line, join, open, rest,
                if (toVote) "/clubs/c1/vote" else "/clubs/c1", shares(onVote = true), shares(onVote = false),
            )
        }
    }

    @Serializable
    private data class Words(val button: String, val note: String, val alt: String, val prompt: String, val link: String, val problem: String, val refused: String)

    @Test fun `what sharing it says`() = replay<String, Words>("club-showing-words") { stage ->
        val picture = Moment.ClubShowing("c", "Tidewater", upNext = stage == ClubStage.UpNext.key, code = "ABCDE23456")
        Words(ClubShare.BUTTON, picture.note, picture.alt, ClubShare.LINK_PROMPT, ClubShare.LINK, ClubShare.PROBLEM, ClubShare.NOT_ALLOWED)
    }

    @Test fun `the picture goes with a link that joins`() {
        val link = Moment.ClubShowing("c", "Tidewater", upNext = false, code = "ABCDE23456").link("https://bookworms.live")
        assertEquals("https://bookworms.live/join/ABCDE23456", link)
        assertEquals("ABCDE23456", InviteCodes.extract(link))
    }
}
