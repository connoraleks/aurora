package live.bookworms.app.clubs

import android.content.ClipboardManager
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.performTouchInput
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubRole
import live.bookworms.rules.FinishTime
import live.bookworms.rules.LastHere
import live.bookworms.rules.TextChapter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** The page with what a club says about its book: as far as you've read, in the book's own order. */
class DiscussionPageTest : OnDiscussion() {
    private val broken = BackendError(500, "XX000", "no")
    private val first = "That first line!"

    private fun fails(part: String, error: BackendError) {
        service.before = { if (it.startsWith(part)) throw error }
    }

    private fun there(words: String) {
        to(words)
        assertTrue(words, page.onNode(says(words)).fetchSemanticsNode().size.height > 0)
    }

    private fun reads(change: (live.bookworms.app.data.ShelfRow) -> live.bookworms.app.data.ShelfRow) {
        service.books = service.books.map { if (it.bookId == ROAD.id) change(it) else it }
    }

    @Test fun `what's said so far is in the book's order, under where you are`() {
        show()
        appears("Showing discussion up to 41%, where you are.")
        for (words in listOf("2 comments further ahead, the next at 68%. Keep reading to unlock.", "What did you think?", first, "I read it three times.", "The map is wrong, and she knows it.", "Page 100", "So that's what the salt is for.")) there(words)
        for (words in listOf("I did not see that coming.", "What an ending.", "These may be out of date", "Share how we rated it")) nowhere(says(words))
        page.everyTargetIsBigEnough()
    }

    @Test fun `the club, the book and who wrote it open`() {
        show()
        appears("TIDEWATER")
        page.onNode(hasText("TIDEWATER") and hasClickAction()).press()
        page.onNode(isHeading() and hasText("The Salt Road")).press()
        called("Ines Duarte").press()
        to(first)
        page.onAllNodes(hasContentDescription("Ana Reyes' page"))[0].press()
        called("Back").press()
        for (way in listOf("React to your comment", "Reply to your comment", "Reply to Ana Reyes")) there(way)
        assertEquals(listOf("club tide", "book salt", "author Ines Duarte", "person ana", "back"), opened)
    }

    @Test fun `all of it shows when you ask for that, and hides again`() {
        show()
        appears("Show everything")
        to("Show everything").press()
        appears("Spoiler shield is off: you see everything.")
        there("Comments past your place are showing.")
        there("What an ending.")
        to("Hide spoilers again").press()
        appears("Showing discussion up to 41%, where you are.")
        nowhere(says("What an ending."))
    }

    @Test fun `a shield that couldn't be changed says so`() {
        show()
        appears("Show everything")
        fails("saveCopy", lost)
        to("Show everything").press()
        appears("You're offline.")
        dialog("OK").press()
        appears("Show everything")
        nowhere(says("What an ending."))
    }

    @Test fun `you log from here, or start it when you don't have it yet`() {
        show()
        appears("Log progress")
        to("Log progress").press()
        assertEquals(listOf("log salt"), opened)
    }

    @Test fun `without a copy only the start shows, and the way to begin`() {
        service.books = emptyList()
        show()
        appears("Log where you are to see discussion up to that point. Until then you only see comments about the start.")
        there(first)
        for (words in listOf("So that's what", "Log progress", "Show everything")) nowhere(says(words))
        to("Start reading").press()
        assertEquals(listOf("read salt"), opened)
    }

    @Test fun `while your library isn't in, nothing is said about your copy`() {
        service.before = { if (it == "library") throw lost }
        show()
        appears(first)
        for (words in listOf("Log progress", "Start reading", "Log where you are", "Show everything", "Showing discussion")) nowhere(says(words))
    }

    @Test fun `once the club is through with it, who was fastest and a picture to share`() {
        talk { it.copy(finished = true) }
        reads { it.copy(status = "finished") }
        service.clubTimes = mapOf("cb-salt" to listOf(FinishTime("ana", "ana_reads", "Ana Reyes", format = "ebook", place = 1, days = 7), FinishTime(ME, "sam", "Sam Rivers", place = 2, days = 9), FinishTime("leo", "leo_reads", "Leo Park", day = 4, percent = 71.9)))
        show()
        appears("You've finished, so everything is visible.")
        for (words in listOf("Share how we rated it", "Fastest finish: Ana", "7 days, ebook", "Leo is on day 4, at 71%", "Shown once the club has met. Each person's clock starts on their own first day.", "What an ending.")) there(words)
        nowhere(says("Comments past your place are showing."))
        to("7 days").press()
        assertEquals("person ana_reads", opened.last())
    }

    @Test fun `a chapter says where you are when the book has them`() {
        service.chapters = ChapterLists(text = listOf(TextChapter("The Harbor", 0.0), TextChapter("The Map", 35.0), TextChapter("The Ferry", 60.0)))
        show()
        appears("You're in The Map. Showing discussion up to where you are.")
    }

    @Test fun `what your reading opened is said, and is new, as what was said since`() {
        service.lastHere = LastHere("2026-12-31T00:00:00+00:00", 20.0)
        show()
        appears("1 comment unlocked since you were last here")
        there("So that's what the salt is for.")
        assertTrue(has(hasText("NEW") and hasText("So that's what the salt is for.")))
        to(first)
        assertFalse(has(hasText("NEW") and hasText(first)))
        to("The map is wrong")
        assertFalse("your own never is", has(hasText("NEW") and hasText("The map is wrong, and she knows it.")))
    }

    @Test fun `each comment says where it's from, when, and what became of it`() {
        role(ClubRole.Admin)
        saying("start") { it.copy(editedAt = "2026-12-30T10:05:00+00:00", hiddenAt = "2026-12-30T10:05:00+00:00") }
        saying("yes") { it.copy(author = null, authorId = null) }
        show()
        appears(first)
        assertTrue(has(hasText("Dec 30 at 10:00 AM · edited") and hasText("Start") and hasText("Hidden by an admin") and hasText("Ana Reyes")))
        to("I read it three times.")
        assertTrue(has(hasText("Former member") and hasText("I read it three times.")))
        assertFalse("they have no page", has(hasContentDescription("Former member's page")))
        to("So that's what")
        assertTrue(has(hasText("The Harbor") and hasText("So that's what the salt is for.")))
    }

    @Test fun `what answers a deleted comment stays, and one you can't see is said to be`() {
        saying("start") { it.copy(deletedAt = "2026-12-31T00:00:00+00:00") }
        talk { talk -> talk.copy(comments = talk.comments + said("lost", "ana", "Exactly this.", 10.0, to = "elsewhere")) }
        show()
        appears("Comment deleted.")
        assertFalse(has(says(first)))
        there("I read it three times.")
        there("Exactly this.")
        assertTrue(has(hasText("Reply to a comment you can't see") and hasText("Exactly this.")))
    }

    @Test fun `a passage stays when what was said on it was deleted`() {
        saying("salt") { it.copy(deletedAt = "2026-12-31T00:00:00+00:00") }
        show()
        appears(first)
        there("Page 100")
        button("Comment").assertExists()
        nowhere(says("So that's what the salt is for."))
    }

    @Test fun `and what answered it there stands by itself`() {
        saying("salt") { it.copy(deletedAt = "2026-12-31T00:00:00+00:00") }
        talk { talk -> talk.copy(comments = talk.comments + said("so", "ana", "I knew it.", 31.25, at = "2026-12-31T09:30:00+00:00", to = "salt", under = "p-salt")) }
        show()
        appears(first)
        there("I knew it.")
        for (words in listOf("So that's what the salt is for.", "Comment deleted.")) nowhere(says(words))
    }

    @Test fun `words some would rather not read are covered, but not your own`() {
        saying("start") { it.copy(body = "What a shit ending.") }
        saying("map") { it.copy(body = "No shit.") }
        show()
        appears("What a s••• ending.")
        there("No shit.")
    }

    @Test fun `and not for who wants to read them`() {
        saying("start") { it.copy(body = "What a shit ending.") }
        show(covers = false)
        appears("What a shit ending.")
    }

    @Test fun `a word back is given and taken, and the ones nobody gave are in a menu`() {
        show()
        appears(first)
        assertTrue("yours is on", has(hasContentDescription("Love, 2") and SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "On")))
        to("Love, 2").press()
        until { asked("react start") == listOf("react start love false") }
        appears("Love, 1")
        to("React to Ana Reyes' comment").press()
        assertFalse("it stands there already", has(hasText("Wow") and hasAnyAncestor(isPopup())))
        pick("Same")
        until { asked("react start").last() == "react start same true" }
        appears("Same, 1")
    }

    @Test fun `an emoji on a passage is given and taken, and any other is a tap away`() {
        show()
        appears(first)
        to("Fire, 2").press()
        until { asked("reactToPassage") == listOf("reactToPassage p-salt fire true") }
        appears("Fire, 3")
        to("Fire, 3").press()
        appears("Fire, 2")
        to("Add a reaction").press()
        page.onNode(hasContentDescription("Heartbroken") and hasAnyAncestor(isPopup())).press()
        appears("Heartbroken, 1")
        assertEquals("reactToPassage p-salt broken true", asked("reactToPassage").last())
    }

    @Test fun `of your own comment you can change and delete it`() {
        role(ClubRole.Admin)
        show()
        appears(first)
        to("More for your comment").press()
        assertEquals(listOf("Reply", "Copy", "Edit", "Delete"), menu())
        pick("Delete")
        appears("Delete your comment?")
        assertTrue(has(says("Replies to it stay.")))
        dialog("Delete").press()
        until { asked("deleteComment") == listOf("deleteComment map") }
        goes("The map is wrong")
    }

    @Test fun `of somebody else's you can report it, and hide it when you run the club`() {
        role(ClubRole.Admin)
        show()
        appears(first)
        to("More for Ana Reyes' comment").press()
        assertEquals(listOf("Reply", "Copy", "Hide", "Report"), menu())
        pick("Hide")
        appears("Hidden by an admin")
        more("Ana Reyes' comment", "Unhide")
        goes("Hidden by an admin")
        assertEquals(listOf("hideComment start", "showComment start"), service.asked.filter { "Comment " in it && !it.startsWith("your") })
    }

    @Test fun `a member can't hide anything`() {
        role(ClubRole.Member)
        show()
        appears(first)
        to("More for Ana Reyes' comment").press()
        assertEquals(listOf("Reply", "Copy", "Report"), menu())
        pick("Report")
        appears("What's wrong?")
        button("Spam").press()
        button("Send report").press()
        until { asked("reportComment").singleOrNull()?.startsWith("reportComment start") == true }
        appears("Reported. Thanks.")
    }

    @Test fun `what's copied is what you read`() {
        saying("start") { it.copy(body = "What a shit ending.") }
        show()
        appears("What a s••• ending.")
        more("Ana Reyes' comment", "Copy")
        page.waitForIdle()
        assertEquals("What a s••• ending.", page.activity.getSystemService(ClipboardManager::class.java).primaryClip?.getItemAt(0)?.text.toString())
    }

    @Test fun `holding a comment opens the same menu, with the words back under a passage`() {
        show()
        appears(first)
        to("So that's what the salt is for.").performTouchInput { longClick() }
        until { menu() == listOf("Reply", "React", "Copy", "Hide", "Report") }
        pick("React")
        appears("Laugh")
        pick("Laugh")
        appears("Laugh, 1")
        assertEquals(listOf("react salt laugh true"), asked("react salt"))
    }

    @Test fun `what couldn't be saved is put back, and said`() {
        role(ClubRole.Admin)
        show()
        appears(first)
        fails("react", broken)
        to("Love, 2").press()
        until { notes.now.value?.text == "Couldn't save that reaction. Try again." }
        appears("Love, 2")
        fails("hideComment", broken)
        more("Ana Reyes' comment", "Hide")
        appears("Couldn't hide that comment.")
        dialog("OK").press()
        assertFalse(has(says("Hidden by an admin")))
    }

    @Test fun `nobody said anything yet`() {
        talk { it.copy(comments = emptyList(), passages = emptyList()) }
        show()
        appears("No comments yet")
        there("Start the conversation. Your comment is tagged with where you are, so nobody behind you sees spoilers.")
    }

    @Test fun `or only further on than you are`() {
        talk { talk -> talk.copy(comments = talk.comments.filter { it.anchor > 50 }, passages = emptyList()) }
        show()
        appears("Nothing you can see yet")
        there("Comments further along unlock as you read.")
    }

    @Test fun `while it's on its way nothing is said to be missing`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("discussion ")) answer.await() }
        show()
        page.waitForIdle()
        for (words in listOf("No comments yet", "Discussion not found", "Couldn't")) assertFalse(words, has(says(words)))
        answer.complete(Unit)
        appears(first)
    }

    @Test fun `it can't be asked, and then it can`() {
        fails("discussion ", lost)
        show()
        appears("You're not connected. Connect to see this discussion.")
        fails("discussion ", broken)
        button("Try again").press()
        appears("Couldn't load this discussion.")
        service.before = {}
        button("Try again").press()
        appears(first)
    }

    @Test fun `what you had stays when it can't be asked again, and says so`() {
        show()
        appears(first)
        fails("discussion ", broken)
        later { model.load() }
        appears("These may be out of date. Couldn't load this discussion.")
        there(first)
    }

    @Test fun `a book that was taken off the club has none`() {
        service.talks = emptyMap()
        show()
        appears("Discussion not found")
        there("The book may have been removed from the club.")
    }

    @Test fun `out of the club nothing of it is left`() {
        show()
        appears(first)
        service.clubPages = emptyMap()
        service.clubs = emptyList()
        service.before = { if (it.startsWith("react")) throw BackendError(403, ClubCareBackend.NOT_YOURS, "no") }
        to("Love, 2").press()
        goes(first)
    }

    @Test @Config(fontScale = 2f, qualifiers = "w320dp-h600dp-xhdpi") fun `at the largest text on a small phone it's all still there`() {
        role(ClubRole.Admin)
        show()
        appears("The Salt Road")
        for (words in listOf("Showing discussion up to 41%, where you are.", "Show everything", "What did you think?", first, "Love, 2", "Reply to Ana Reyes", "More for Ana Reyes' comment", "I read it three times.", "So that's what the salt is for.", "Add a reaction")) there(words)
        page.everyTargetIsBigEnough()
    }

    private fun menu() = page.onAllNodes(hasClickAction() and hasAnyAncestor(isPopup())).fetchSemanticsNodes().map { it.config[SemanticsProperties.Text].joinToString() }
}
