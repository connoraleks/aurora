package live.bookworms.app.shelves

import android.content.ClipboardManager
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import androidx.test.espresso.Espresso
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.MyShelf
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.row
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.ShelfAudience
import live.bookworms.rules.WhoSees
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** One of your own shelves on its page. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class OwnShelfTest : OnShelf() {
    private fun yours(id: String = "rainy") = service.mine.first { it.id == id }
    private fun change(to: (MyShelf) -> MyShelf) { service.mine = service.mine.map { if (it.id == "rainy") to(it) else it } }
    private fun show(library: WhoSees? = WhoSees.FriendsAndClubs) {
        open("rainy", library = library)
        appears("Your shelf")
    }

    /** As they stand on the page. */
    private fun order() = service.books.map { it.book.title }.distinct().filter { has(hasText(it) and hasClickAction()) }.sortedBy { button(it).fetchSemanticsNode().positionInRoot.y }
    private fun handle(title: String) = called("Move $title")
    private fun told(what: String) = until { what in service.asked }
    private val switch get() = page.onNode(isToggleable() and hasText("Number the books"))

    @Test fun `it says what the shelf is, and a book on it opens`() {
        show()
        assertTrue(has(isHeading() and hasText("Rainy days")))
        for (words in listOf("Your shelf · 2 books", "For when it pours.", "Kettle and Crow", "Ida Renn", "Starts the same as your library.")) assertTrue(words, has(hasText(words)))
        for (words in listOf("Report", "Save a copy", "Replies", "Cheers from friends", "You've read")) assertFalse(words, has(says(words)))
        assertEquals(listOf("Kettle and Crow", "Tide Charts"), order())
        button("Tide Charts").press()
        assertEquals(listOf("book book-tide"), opened)
        // Holding it has the menu of your copy.
        button("Kettle and Crow").performSemanticsAction(SemanticsActions.OnLongClick)
        pick("Log progress")
        assertEquals(listOf("book book-tide", "log kettle"), opened)
    }

    @Test fun `your own words stay as you wrote them, and a friend's are covered`() {
        change { it.copy(description = "Shit weather.") }
        becomes("rainy") { it.copy(suggestions = it.suggestions.map { one -> one.copy(note = "Shit, it's good.") }) }
        show()
        assertTrue(has(hasText("Shit weather.")))
        assertFalse(has(says("Shit, it's good.")))
    }

    @Test fun `one saved from a friend says whose it was`() {
        becomes("rainy") { it.copy(copiedFrom = SharedShelf.CopiedFrom(service.somebody("ana"), "cozy", "Cozy for beginners")) }
        show()
        button("Saved from Ana's shelf").press()
        assertEquals(listOf("shelf cozy"), opened)
    }

    @Test fun `it gets another name and another description`() {
        show()
        called("Rename this shelf").press()
        appears("Rename shelf")
        write("Name", "someday")
        page.onNode(hasText("Save") and hasClickAction() and hasAnyAncestor(isDialog())).press()
        appears("You already have a shelf")
        write("Name", "Wet days")
        write("Description", "")
        page.onNode(hasText("Save") and hasClickAction() and hasAnyAncestor(isDialog())).press()
        told("changeShelf rainy Wet days null")
        goes("Rename shelf")
        assertTrue(has(isHeading() and hasText("Wet days")))
        assertFalse(has(hasText("For when it pours.")))
    }

    @Test fun `who can see it is picked from three, the link too`() {
        show()
        called("Who can see it: Friends and clubmates. Choose another").press()
        appears("Who can see “Rainy days”?")
        page.onNode(isSelectable() and hasText("Same as my library (friends and clubmates)")).assertIsSelected()
        page.onNode(isSelectable() and hasText("Anyone with the link")).performClick()
        told("changeAudience rainy link")
        until { has(hasText("Opens without an account too. Never a private book.")) }
        page.onNode(isSelectable() and hasText("Anyone with the link")).assertIsSelected()
        dialogCalled("Close").press()
        goes("Who can see “Rainy days”?")
        assertTrue(has(hasContentDescription("Who can see it: Anyone with the link. Choose another")))
    }
    private fun dialogCalled(name: String) = page.onNode(hasContentDescription(name) and hasClickAction() and hasAnyAncestor(isDialog()))

    @Test fun `only me closes the ways to share it`() {
        becomes("rainy") { it.copy(sharedAt = "2026-12-27T10:00:00Z") }
        change { it.copy(audience = "private") }
        show()
        assertTrue(has(hasText("Only you can open this shelf, so there is nothing to share yet.")))
        for (words in listOf("Share with friends", "Shared with friends", "Send to one friend", "Copy link", "Shared Dec 27.")) assertFalse(words, has(says(words)))
    }

    @Test fun `and so does a library that only you see, but for a shelf with a link`() {
        show(WhoSees.OnlyMe)
        assertTrue(has(hasText("Your library is set to Only me, so this shelf is too. Pick “Anyone with the link” to share it anyway.")))
        assertFalse(has(says("Copy link")))
        later { mine.show("rainy", ShelfAudience.Link) }
        appears("Copy link")
        assertFalse(has(says("Your library is set to Only me")))
    }

    @Test fun `while nobody said who sees your library it says what it knows`() {
        show(null)
        assertTrue(has(hasContentDescription("Who can see it: Same as my library. Choose another")))
        assertTrue(has(hasText("Copy link")))
    }

    @Test fun `the books are numbered in your order, and the switch goes back when it can't be saved`() {
        show()
        assertFalse(has(hasContentDescription("Number 1")))
        switch.assertIsOff().performClick()
        told("numberShelf rainy true")
        switch.assertIsOn()
        assertTrue(has(hasContentDescription("Number 1")) && has(hasContentDescription("Number 2")))
        refuses("numberShelf")
        switch.performClick()
        appears("That didn't save.")
        dialog("OK").press()
        switch.assertIsOn()
    }

    @Test fun `without your other shelves the page is asked how it is after a change`() {
        refuses("shelves", lost)
        show()
        switch.assertIsOff().performClick()
        told("numberShelf rainy true")
        until { has(hasContentDescription("Number 2")) }
        switch.assertIsOn()
    }

    @Test fun `it asks before friends hear of it, and that's once`() {
        show()
        button("Share with friends").press()
        appears("Share this shelf with friends?")
        assertTrue(has(hasText("It shows once in their Activity, with your notes. Books you keep private stay out of it.")))
        dialog("Cancel").press()
        goes("It shows once in their Activity")
        assertEquals(emptyList<String>(), asked("shareShelf"))
        button("Share with friends").press()
        dialog("Share").press()
        told("shareShelf rainy")
        appears("Shared with friends")
        button("Shared with friends").assertIsNotEnabled()
        assertTrue(has(hasText("Shared Dec 31.")))
        // Now they can answer.
        assertTrue(has(hasText("Nothing yet. Friends who open your shelf can answer here.")))
    }

    @Test fun `while it's being shared a second tap does nothing`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("shareShelf")) answer.await() }
        show()
        button("Share with friends").press()
        dialog("Share").press()
        appears("Sharing…")
        button("Sharing…").assertIsNotEnabled()
        answer.complete(Unit)
        appears("Shared with friends")
        assertEquals(1, asked("shareShelf").size)
    }

    @Test fun `one that can't be shared says why`() {
        open("someday")
        appears("Your shelf")
        button("Share with friends").press()
        dialog("Share").press()
        appears("Put a book on the shelf first.")
        dialog("OK").press()
        assertTrue(has(hasText("Share with friends")))
    }

    @Test fun `a lost answer is looked at before it says anything`() {
        show()
        loses("shareShelf")
        button("Share with friends").press()
        dialog("Share").press()
        appears("Shared with friends")
        assertFalse(has(isDialog()))
    }

    @Test fun `its link is copied`() {
        show()
        button("Copy link").press()
        appears("Link copied")
        assertEquals("https://bookworms.live/shelves/rainy", page.activity.getSystemService(ClipboardManager::class.java).primaryClip!!.getItemAt(0).text)
    }

    @Test fun `once shared it says what came of it`() {
        val (ana, leo) = listOf("ana", "leo").map(service::somebody)
        becomes("rainy") { it.copy(sharedAt = "2026-12-27T10:00:00Z", cheers = listOf(GivenCheer("clap", "ana"), GivenCheer("fire", "leo")), replies = listOf(service.said("a2", ana, "Mine too.")), copies = SharedShelf.Copies(1, leo.displayName)) }
        show()
        for (words in listOf("Shared Dec 27. 2 cheers, 1 reply, and Leo saved a copy.", "Cheers from friends", "Mine too.")) assertTrue(words, has(hasText(words)))
        assertTrue(has(hasContentDescription("Applause, 1")) && has(hasContentDescription("On fire, 1")))
        assertFalse("you don't cheer yourself", has(hasClickAction() and hasContentDescription("Applause, 1")))
    }

    @Test fun `what a friend suggested goes on it with one tap`() {
        show()
        for (words in listOf("Suggested by friends", "Leo thinks A Thief of Tea belongs here", "“It's the rainiest.”")) assertTrue(words, has(hasText(words)))
        button("Leo thinks A Thief of Tea belongs here").press()
        assertEquals(listOf("book book-tea"), opened)
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("decideSuggestion")) answer.await() }
        called("Add A Thief of Tea to this shelf").press()
        appears("Adding…")
        called("Not this one: A Thief of Tea").assertIsNotEnabled()
        answer.complete(Unit)
        goes("Suggested by friends")
        assertEquals(listOf("decideSuggestion g1 true"), asked("decideSuggestion"))
        assertEquals("A Thief of Tea is on the shelf.", notes.now.value?.text)
        until { order() == listOf("Kettle and Crow", "Tide Charts", "A Thief of Tea") }
        for (words in listOf("It's the rainiest.", "Suggested by Leo", "Your shelf · 3 books")) assertTrue(words, has(hasText(words)))
    }

    @Test fun `or doesn't, and nobody is told`() {
        becomes("rainy") { it.copy(suggestions = it.suggestions + service.suggested("g2", null, INN)) }
        show()
        assertTrue(has(hasText("A friend thinks The Inn at Low Water belongs here")))
        called("Not this one: A Thief of Tea").press()
        goes("A Thief of Tea")
        assertEquals(listOf("decideSuggestion g1 false"), asked("decideSuggestion"))
        assertEquals(null, notes.now.value)
        refuses("decideSuggestion", lost)
        called("Not this one: The Inn at Low Water").press()
        appears("You're offline.")
        dialog("OK").press()
        assertTrue(has(hasText("A friend thinks The Inn at Low Water belongs here")))
    }

    @Test fun `an answer that's saved shows, also when the page can't be asked again`() {
        show()
        refuses("sharedShelf", lost)
        called("Not this one: A Thief of Tea").press()
        goes("Suggested by friends")
        called("Add a note on Tide Charts").press()
        write("Note on Tide Charts", "For the sound of it.")
        button("Save").press()
        until { has(hasText("For the sound of it.")) && !has(hasSetTextAction()) }
        button("Share with friends").press()
        dialog("Share").press()
        appears("Shared with friends")
    }

    private val note get() = field("Note on Kettle and Crow")
    private fun noting(words: String? = null) {
        called(if (has(hasContentDescription("Edit the note on Kettle and Crow"))) "Edit the note on Kettle and Crow" else "Add a note on Kettle and Crow").press()
        until { has(hasSetTextAction() and hasText("Note on Kettle and Crow")) }
        words?.let { note.performTextReplacement(it) }
    }

    @Test fun `a note says why a book is there, and is changed and taken off again`() {
        show()
        noting(" The rain in it is a character. ")
        note.assertIsFocused()
        button("Save").press()
        told("noteOnShelf rainy kettle 'The rain in it is a character.'")
        until { !has(hasSetTextAction()) && has(hasText("The rain in it is a character.")) }
        noting()
        assertTrue("it starts with what's there", has(hasSetTextAction() and hasText("The rain in it is a character.")))
        button("Cancel").press()
        until { !has(hasSetTextAction()) }
        noting("")
        button("Save").press()
        told("noteOnShelf rainy kettle null")
        until { has(hasContentDescription("Add a note on Kettle and Crow")) }
        assertEquals(2, asked("noteOnShelf").size)
    }

    @Test fun `while it's changed its words stand in the box alone`() {
        show()
        noting("The rain in it is a character.")
        button("Save").press()
        until { !has(hasSetTextAction()) }
        assertTrue(has(hasText("The rain in it is a character.")))
        noting()
        assertFalse(has(hasText("The rain in it is a character.") and !hasSetTextAction()))
        button("Cancel").press()
        until { !has(hasSetTextAction()) }
        assertTrue("left as it was", has(hasText("The rain in it is a character.")))
    }

    @Test fun `one that's as it was asks nothing`() {
        show()
        noting()
        button("Save").press()
        until { !has(hasSetTextAction()) }
        assertEquals(emptyList<String>(), asked("noteOnShelf"))
    }

    @Test fun `a note that's too long is pointed out, and none of it is cut`() {
        show()
        noting("a".repeat(230))
        assertTrue(has(hasText("230/280")))
        note.performTextReplacement("a".repeat(281))
        appears("That's 281 characters. This can have 280.")
        button("Save").assertIsNotEnabled()
        note.performTextReplacement("a".repeat(280))
        goes("That's 281 characters")
        button("Save").press()
        told("noteOnShelf rainy kettle '${"a".repeat(280)}'")
    }

    @Test fun `a half-typed note stays while its book moves, the page is asked again and the phone turns`() {
        show()
        noting("The rain in it")
        handle("Kettle and Crow").press()
        pick("Move down")
        told("orderBooks rainy tide,kettle")
        until { order() == listOf("Tide Charts", "Kettle and Crow") }
        later { model("rainy").load() }
        page.waitForIdle()
        assertTrue(has(hasSetTextAction() and hasText("The rain in it")))
        turn.emulateSavedInstanceStateRestore()
        until { has(hasSetTextAction() and hasText("The rain in it")) }
        button("Save").press()
        told("noteOnShelf rainy kettle 'The rain in it'")
    }

    @Test fun `what couldn't be saved stays in the box`() {
        show()
        refuses("noteOnShelf")
        noting("The rain in it")
        button("Save").press()
        appears("Couldn't save the note. Try again.")
        assertTrue(has(hasSetTextAction() and hasText("The rain in it")))
        service.before = {}
        button("Save").press()
        until { !has(hasSetTextAction()) }
        assertTrue(has(hasText("The rain in it")))
    }

    @Test fun `while one is being saved no other is begun, so it's still there when it couldn't be`() {
        show()
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("noteOnShelf")) { hold.await(); throw BackendError(500, "XX000", "no") } }
        noting("The rain in it")
        button("Save").press()
        told("noteOnShelf rainy kettle 'The rain in it'")
        called("Add a note on Tide Charts").assertIsNotEnabled()
        hold.complete(Unit)
        appears("Couldn't save the note. Try again.")
        assertTrue(has(hasSetTextAction() and hasText("The rain in it")))
        called("Add a note on Tide Charts").assertIsEnabled()
    }

    @Test fun `Back asks about one that's half typed, and so does another book's`() {
        show()
        noting("The rain in it")
        page.waitForIdle()
        page.runOnUiThread { page.activity.onBackPressedDispatcher.onBackPressed() }
        appears("Discard what you wrote?")
        dialog("Keep writing").press()
        goes("Discard what you wrote?")
        called("Add a note on Tide Charts").press()
        appears("Discard what you wrote?")
        dialog("Discard").press()
        until { has(hasSetTextAction() and hasText("Note on Tide Charts")) && !has(hasSetTextAction() and hasText("Note on Kettle and Crow")) }
        assertFalse("it starts empty", has(hasSetTextAction() and hasText("The rain in it")))
        assertEquals(emptyList<String>(), opened)
        // Nothing is typed in this one.
        called("Back").press()
        until { opened == listOf("back") }
    }

    @Test fun `a book that left the shelf takes its half-typed note along`() {
        show()
        noting("The rain in it")
        handle("Kettle and Crow").press()
        pick("Take off this shelf")
        until { !has(hasSetTextAction()) }
        called("Back").press()
        until { opened == listOf("back") }
    }

    @Test fun `a book is dragged to another place, and that's saved when it's let go`() {
        change { it.copy(books = listOf("kettle", "tide", "goblin"), numbered = true) }
        show()
        button("Add books").performScrollTo()
        val down = button("Tide Charts").fetchSemanticsNode().positionInRoot.y - button("Kettle and Crow").fetchSemanticsNode().positionInRoot.y
        handle("Kettle and Crow").performTouchInput { swipe(center, center + Offset(0f, down * 0.9f), 400) }
        told("orderBooks rainy tide,kettle,goblin")
        assertEquals(listOf("Tide Charts", "Kettle and Crow", "The Goblin Almanac"), order())
        assertEquals(1, asked("orderBooks").size)
        until { yours().books == listOf("tide", "kettle", "goblin") }
        assertEquals(listOf("Tide Charts", "Kettle and Crow", "The Goblin Almanac"), order())
    }

    @Test fun `an order that couldn't be saved goes back in sight`() {
        show()
        refuses("orderBooks")
        handle("Tide Charts").press()
        pick("Move up")
        appears("That didn't save.")
        dialog("OK").press()
        until { order() == listOf("Kettle and Crow", "Tide Charts") }
    }

    @Test fun `a book comes off, and Undo brings it back with its note`() {
        becomes("rainy") { it.copy(books = listOf(SharedShelf.Entry("kettle", KETTLE, "The rain in it."))) }
        show()
        assertTrue(has(hasText("The rain in it.")))
        handle("Kettle and Crow").press()
        pick("Take off this shelf")
        until { order() == listOf("Tide Charts") }
        told("takeOffShelf rainy kettle")
        until { notes.now.value?.text == "Kettle and Crow is off this shelf. It stays in your library." }
        // The last one has nowhere to go, and still comes off.
        handle("Tide Charts").press()
        assertFalse(has(hasText("Move up")) || has(hasText("Move down")))
        page.runOnUiThread { Espresso.pressBackUnconditionally() }
        page.runOnIdle { notes.undo() }
        until { order() == listOf("Kettle and Crow", "Tide Charts") && has(hasText("The rain in it.")) }
    }

    @Test fun `books are added from your library`() {
        open("someday")
        appears("No books on this shelf yet.")
        button("Add books").press()
        appears("Add to Someday")
        called("Add Tide Charts").press()
        told("putOnShelf someday tide")
        dialogCalled("Close").press()
        goes("Add to Someday")
        assertEquals(listOf("Tide Charts"), order())
        assertFalse(has(hasText("No books on this shelf yet.")))
    }

    @Test fun `without your other shelves it says so instead of doing nothing`() {
        refuses("shelves", lost)
        show()
        button("Add books").press()
        appears("Couldn't load your shelves.")
        dialog("OK").press()
        service.before = {}
        button("Add books").press()
        appears("Add to Rainy days")
    }

    @Test fun `of 300 books it shows 50 and then all, and the end is the real end`() {
        service.books = (1..300).map { row("Book $it", "finished", 100.0, "Ann Author", id = "b$it") }
        change { it.copy(books = service.books.map { row -> row.id }) }
        becomes("rainy") { it.copy(suggestions = emptyList()) }
        show()
        assertTrue(has(hasText("Book 50")))
        assertFalse(has(hasText("Book 51")))
        handle("Book 1").press()
        pick("Move to the end")
        until { yours().books.last() == "b1" && !has(hasText("Book 1")) }
        assertTrue(has(hasText("Book 51")))
        button("Show all 300").press()
        until { has(hasText("Book 300")) && has(hasText("Book 1")) }
        button("Show fewer").press()
        until { !has(hasText("Book 300")) }
    }

    @Test fun `the book whose note is being written stays in sight`() {
        service.books = (1..60).map { row("Book $it", "finished", 100.0, "Ann Author", id = "b$it") }
        change { it.copy(books = service.books.map { row -> row.id }) }
        show()
        called("Add a note on Book 1").press()
        write("Note on Book 1", "First")
        handle("Book 1").press()
        pick("Move to the end")
        until { yours().books.last() == "b1" }
        assertTrue(has(hasSetTextAction() and hasText("First")))
    }

    @Test fun `from a reply in Activity it opens at the replies`() {
        change { it.copy(description = "Line.\n".repeat(60)) }
        becomes("rainy") { it.copy(sharedAt = "2026-12-27T10:00:00Z", replies = listOf(service.said("a2", service.somebody("ana"), "Mine too."))) }
        open("rainy", atReplies = true)
        appears("Mine too.")
        page.waitForIdle()
        page.onNode(hasText("Mine too.")).assertIsDisplayed()
    }

    @Test fun `one that was deleted meanwhile says so`() {
        show()
        called("Rename this shelf").press()
        appears("Rename shelf")
        service.mine = service.mine.filter { it.id != "rainy" }
        later { mine.load() }
        appears("That shelf isn't there anymore")
        goes("Rename shelf")
    }

    @Test fun `everything can be tapped`() {
        show()
        page.everyTargetIsBigEnough()
        noting("The rain in it")
        page.everyTargetIsBigEnough()
    }

    @Test @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    fun `on a small phone with large text all of it is there`() {
        change { it.copy(name = "Everything I would read again on a rainy Sunday afternoon", numbered = true) }
        becomes("rainy") { it.copy(sharedAt = "2026-12-27T10:00:00Z", cheers = listOf(GivenCheer("clap", "ana"))) }
        show()
        for (words in listOf("Kettle and Crow", "Shared with friends", "Copy link", "Number the books", "Leo thinks A Thief of Tea belongs here", "Add books")) assertTrue(words, has(hasText(words)))
        noting("The rain in it")
        page.everyTargetIsBigEnough()
        val title = button("Kettle and Crow").fetchSemanticsNode()
        assertTrue("its title has room: ${title.size}", title.size.width >= with(page.density) { 110 * density })
    }
}
