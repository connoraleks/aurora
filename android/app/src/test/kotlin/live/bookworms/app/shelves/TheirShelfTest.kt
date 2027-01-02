package live.bookworms.app.shelves

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performSemanticsAction
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.ShelfAudience
import live.bookworms.rules.ShelfViewer
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** A friend's shelf on its own page, or one you only have the link to. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class TheirShelfTest : OnShelf() {
    private fun stranger() = becomes { it.copy(viewer = ShelfViewer.Link, audience = ShelfAudience.Link, canAnswer = false, cheers = emptyList(), replies = emptyList(), sharedAt = null) }

    @Test fun `it says what the shelf is, and how much of it you've read`() {
        open()
        appears("Cozy for beginners")
        assertTrue(has(isHeading() and hasText("Cozy for beginners")))
        for (words in listOf("Ana", "· 3 books · numbered", "Start here.", "You've read 1 of 3", "Ana's order", "The Goblin Almanac", "Tess Marrow", "The one everyone means.", "Warmest of them.", "Suggested by Leo", "Read", "Reading, 41%", "No Salt Road?")) assertTrue(words, has(hasText(words)))
        for (words in listOf("Number 1", "Number 2", "Number 3", "Applause, 1")) assertTrue(words, has(hasContentDescription(words)))
        called("Ana Reyes").press()
        button("Kettle and Crow").press()
        assertEquals(listOf("person ana_reads", "book book-kettle"), opened)
        assertFalse("its own page has yours", has(says("Who can see it")))
    }

    @Test fun `words some would rather not read are covered`() {
        becomes { it.copy(description = "A shit good start.", books = it.books.map { entry -> entry.copy(note = entry.note?.let { "Shit, fine." }) }) }
        open()
        appears("Cozy for beginners")
        assertFalse(has(says("shit")) || has(says("Shit")))
    }

    @Test fun `with only its link you read it, save it and add from it, and no more`() {
        stranger()
        open()
        appears("Cozy for beginners")
        for (words in listOf("Save a copy", "Add 1 to Want to read")) assertTrue(words, has(hasText(words)))
        for (words in listOf("Suggest a book", "Replies", "Reply")) assertFalse(words, has(hasText(words)))
        assertFalse(has(says("Applause")))
    }

    @Test fun `who may see but not answer reads the replies`() {
        becomes { it.copy(canAnswer = false) }
        open()
        appears("No Salt Road?")
        assertFalse(has(hasSetTextAction()))
        assertFalse(has(hasText("Suggest a book")))
        becomes { it.copy(replies = emptyList()) }
        later { model("cozy").load() }
        appears("Nothing yet.")
    }

    @Test fun `a cheer shows at once, and goes back when it can't be sent`() {
        open()
        appears("Cozy for beginners")
        called("On fire").press()
        until { has(hasContentDescription("On fire, 1")) }
        until { asked("cheer shelf") == listOf("cheer shelf cozy fire true") }
        refuses("cheer")
        called("Applause, 1").press()
        until { asked("cheer shelf").size == 2 }
        until { has(hasContentDescription("Applause, 1")) }
    }

    @Test fun `what you don't have goes on your list in one go, and it says how many`() {
        open()
        appears("Add 1 to Want to read")
        button("Add 1 to Want to read").press()
        appears("Added 1 book to Want to read.")
        until { has(hasText("On your list")) }
        assertFalse(has(hasText("Add 1 to Want to read")))
        assertEquals(1, asked("addShelfToList").size)
    }

    @Test fun `one thing at a time, and a second tap does nothing`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("addShelfToList")) answer.await() }
        open()
        appears("Add 1 to Want to read")
        button("Add 1 to Want to read").press()
        appears("Working…")
        button("Save a copy").assertIsNotEnabled()
        button("Suggest a book").assertIsNotEnabled()
        answer.complete(Unit)
        goes("Working…")
        assertEquals(1, asked("addShelfToList").size)
    }

    @Test fun `one that couldn't be added says so and can go again`() {
        open()
        appears("Add 1 to Want to read")
        refuses("addShelfToList", lost)
        button("Add 1 to Want to read").press()
        appears("You're offline.")
        dialog("OK").press()
        assertTrue(has(hasText("Add 1 to Want to read")))
    }

    @Test fun `a book you don't have is added from its row, and holding it offers the rest`() {
        open()
        appears("Cozy for beginners")
        called("Add The Inn at Low Water to Want to read").press()
        until { has(hasText("On your list")) }
        assertEquals("want_to_read", service.books.first { it.bookId == INN.id }.status)
        until { !has(hasText("Add 1 to Want to read")) }
        // Yours has the menu of your own copy.
        button("Kettle and Crow").performSemanticsAction(SemanticsActions.OnLongClick)
        pick("Log progress")
        assertEquals(listOf("log kettle"), opened)
    }

    @Test fun `holding one that isn't yours offers the places for it`() {
        open()
        appears("The Inn at Low Water")
        until { yourBooks.books.value != null }
        button("The Inn at Low Water").performSemanticsAction(SemanticsActions.OnLongClick)
        pick("Reading now")
        until { has(hasText("Reading, 0%")) }
    }

    @Test fun `a copy is saved once, said, and opened`() {
        open()
        appears("Save a copy")
        button("Save a copy").press()
        until { opened.isNotEmpty() }
        val copy = service.mine.last()
        assertEquals("Cozy for beginners", copy.name)
        assertEquals(listOf("shelf ${copy.id}"), opened)
        assertEquals("Saved to your shelves. This copy is yours to change.", notes.now.value?.text)
        assertEquals(1, asked("copyShelf").size)
    }

    @Test fun `a copy whose answer got lost is found, not made twice`() {
        open()
        appears("Save a copy")
        loses("copyShelf")
        button("Save a copy").press()
        until { opened.isNotEmpty() }
        assertEquals(1, service.mine.count { it.name.startsWith("Cozy") })
        assertEquals("shelf ${service.mine.last().id}", opened.single())
    }

    @Test fun `a full set of shelves says what to do`() {
        service.refusesShelves = "up to 100"
        open()
        appears("Save a copy")
        button("Save a copy").press()
        appears("You can have up to 100 shelves.")
        assertTrue(has(hasText("Delete one to save a copy.")))
        assertTrue(opened.isEmpty())
    }

    @Test fun `a book you suggested waits, and can be taken back`() {
        becomes { it.copy(suggestions = listOf(service.suggested("mine", null, TEA).copy(from = service.you))) }
        open()
        appears("You suggested A Thief of Tea. Ana hasn't answered yet.")
        called("Take back A Thief of Tea").press()
        appears("Taken back.")
        goes("You suggested")
        assertEquals(listOf("takeBackSuggestion mine"), asked("takeBack"))
    }

    @Test fun `a reply goes up once the database has it, and the button and the card count it`() {
        open()
        appears("Reply to Ana…")
        assertTrue(has(hasText("1 reply")))
        assertTrue(has(hasText("1") and hasContentDescription("1 reply")))
        write("Reply to Ana…", "Start with the Inn.")
        button("Reply").press()
        until { has(hasText("2 replies")) }
        assertTrue(has(hasText("2") and hasContentDescription("2 replies")))
        assertTrue(has(hasText("Start with the Inn.")))
        assertEquals(listOf("answerShelf cozy Start with the Inn."), asked("answerShelf"))
    }

    @Test fun `one that's too long is pointed out, whole`() {
        open()
        appears("Reply to Ana…")
        write("Reply to Ana…", "x".repeat(1001))
        appears("That's 1,001 characters. This can have 1,000.")
        button("Reply").assertIsNotEnabled()
        assertTrue(has(hasText("x".repeat(1001))))
    }

    @Test fun `a reply you're writing isn't lost by a slip`() {
        open()
        appears("Reply to Ana…")
        write("Reply to Ana…", "Half a th")
        called("Back").press()
        appears("Discard what you wrote?")
        assertTrue(opened.isEmpty())
        dialog("Keep writing").press()
        goes("Discard what you wrote?")
        turn.emulateSavedInstanceStateRestore()
        appears("Half a th")
        called("Back").press()
        appears("Discard what you wrote?")
        dialog("Discard").press()
        until { opened == listOf("back") }
    }

    @Test fun `replies can be reported, and your own deleted`() {
        becomes { it.copy(replies = it.replies + service.said("a2", service.you, "Mine.")) }
        open()
        appears("Mine.")
        button("Delete").press()
        appears("Delete this reply?")
        dialog("Delete").press()
        goes("Mine.")
        assertEquals(listOf("removeShelfReply a2"), asked("removeShelfReply"))
        page.onNode(hasText("Report") and !hasContentDescription("Report this shelf")).press()
        appears("Report reply")
    }

    @Test fun `the shelf itself can be reported`() {
        open()
        appears("Cozy for beginners")
        called("Report this shelf").press()
        appears("Report shelf")
        page.onNode(hasText("Spam", substring = true) and androidx.compose.ui.test.isSelectable()).press()
        dialog("Send report").press()
        until { asked("reportShelf").size == 1 }
        assertTrue(asked("reportShelf").single().startsWith("reportShelf cozy spam"))
    }

    @Test fun `a long shelf shows eight books until you ask for all`() {
        long(12)
        open()
        appears("Show all 12")
        assertTrue(has(hasText("Book 8")))
        assertFalse(has(hasText("Book 9")))
        button("Show all 12").press()
        appears("Book 12")
        assertTrue(has(hasContentDescription("Number 12")))
        button("Show fewer").press()
        goes("Book 12")
    }

    @Test fun `eight fit without a button, and an empty one says so`() {
        long(8)
        open()
        appears("Book 8")
        assertFalse(has(says("Show all")))
        becomes { it.copy(books = emptyList()) }
        later { model("cozy").load() }
        appears("No books on this shelf yet.")
        assertFalse(has(says("You've read")))
    }

    @Test fun `from a reply in Activity it opens at the replies`() {
        long(12)
        becomes { it.copy(description = "Line.\n".repeat(60)) }
        open(atReplies = true)
        appears("No Salt Road?")
        page.waitForIdle()
        page.onNode(hasText("No Salt Road?")).assertIsDisplayed()
    }

    @Test fun `else at its top, and the button goes to them`() {
        becomes { it.copy(description = "Line.\n".repeat(60)) }
        open()
        appears("No Salt Road?")
        page.waitForIdle()
        page.onNode(hasText("No Salt Road?")).assertIsNotDisplayed()
        button("1 reply").press()
        page.waitForIdle()
        page.onNode(hasText("No Salt Road?")).assertIsDisplayed()
    }

    @Test fun `a copy says where it came from, and leads there while it can be opened`() {
        becomes { it.copy(copiedFrom = SharedShelf.CopiedFrom(service.somebody("leo"), "first", "First")) }
        open()
        appears("Saved from Leo's shelf")
        button("Saved from Leo's shelf").press()
        assertEquals(listOf("shelf first"), opened)
        becomes { it.copy(copiedFrom = SharedShelf.CopiedFrom(null, null, "First")) }
        later { model("cozy").load() }
        appears("Saved from a friend's shelf")
        assertFalse(has(hasText("Saved from a friend's shelf") and androidx.compose.ui.test.hasClickAction()))
    }

    @Test fun `gone is gone, and not connected isn't`() {
        open("nowhere")
        appears("That shelf isn't there anymore")
        assertTrue(has(hasText("It was deleted, or its owner changed who can see it.")))
    }

    @Test fun `without a connection it says that, and asks again`() {
        refuses("sharedShelf", lost)
        open()
        appears("You're not connected. Connect to see this shelf.")
        assertFalse(has(says("isn't there anymore")))
        service.before = {}
        button("Try again").press()
        appears("Cozy for beginners")
    }

    @Test fun `what's on the screen stays when it can't be asked again`() {
        open()
        appears("Cozy for beginners")
        refuses("sharedShelf", broken)
        later { model("cozy").load() }
        appears("These may be out of date. Couldn't load this shelf.")
        assertTrue(has(hasText("The Goblin Almanac")))
    }

    @Test fun `whoever you block is off it at once`() {
        open()
        appears("No Salt Road?")
        later { store.block(service.somebody("leo")) }
        goes("No Salt Road?")
        goes("Suggested by Leo")
        assertFalse(has(hasContentDescription("Applause, 1")))
        later { store.block(service.somebody("ana")) }
        appears("That shelf isn't there anymore")
    }

    @Test fun `everything is large enough to touch`() {
        becomes { it.copy(suggestions = listOf(service.suggested("mine", null, TEA).copy(from = service.you)), copiedFrom = SharedShelf.CopiedFrom(service.somebody("leo"), "first", "First")) }
        long(12)
        open()
        appears("Show all 12")
        page.everyTargetIsBigEnough()
    }

    @Test @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    fun `on a small phone with large text all of it is there`() {
        becomes { it.copy(name = "Everything I would read again on a rainy Sunday afternoon", owner = it.owner.copy(displayName = "Maximiliana Featherstonehaugh Reyes")) }
        open()
        appears("Everything I would read again")
        for (words in listOf("Add 1 to Want to read", "Save a copy", "Suggest a book", "The Inn at Low Water", "Warmest of them.")) assertTrue(words, has(hasText(words)))
        page.everyTargetIsBigEnough()
    }

    private fun long(count: Int) = becomes { it.copy(books = (1..count).map { n -> SharedShelf.Entry(null, SpaceBook("long-$n", "Book $n", listOf("Ann Author"))) }) }
}
