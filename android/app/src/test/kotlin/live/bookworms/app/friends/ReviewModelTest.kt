package live.bookworms.app.friends

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Reply
import live.bookworms.app.data.copiesIn
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ReportReason
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ReviewModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withActivity().apply {
        replies = mapOf("r-ana" to listOf(Reply("a1", somebody("leo"), "First!", before(20)), Reply("a2", somebody("priya"), "Same here.", before(10))))
    }
    private val lost = BackendError(null, "offline", "")
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val friends by lazy { main.kept(FriendStore(service, copies, ME, Notes()) { NOON }) }
    private val activity by lazy { main.kept(ActivityStore(service, friends, copies, ME, Notes()) { NOON }) }

    private fun opened(copy: String = "r-ana", work: suspend (ReviewModel) -> Unit) = runBlocking {
        friends.load(force = true)
        work(main.kept(ReviewModel(service, activity, friends, copy)).also { it.load() })
    }
    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private val ReviewModel.now get() = page.value
    private val ReviewModel.said get() = now.thread!!.replies.map { it.body }

    @Test fun `it asks for the review and its replies`() = opened { model ->
        assertEquals("I read it twice.", model.now.thread!!.card.review)
        assertEquals(listOf("First!", "Same here."), model.said)
        assertNull(model.now.old)
        assertFalse(model.now.gone)
    }

    @Test fun `one that isn't there is gone, also when it was`() = opened { model ->
        service.reviewed = emptyList()
        model.load()
        assertTrue(model.now.gone)
        assertNull(model.now.thread)
        service.withActivity()
        model.load()
        assertFalse(model.now.gone)
    }

    @Test fun `what can't be asked keeps what shows, and says so`() = opened { model ->
        service.before = { throw lost }
        model.load()
        assertEquals(2, model.said.size)
        assertEquals(Old.Offline, model.now.old)
        service.before = {}
        model.load()
        assertNull(model.now.old)
    }

    @Test fun `without a connection it isn't gone`() = runBlocking {
        service.before = { throw lost }
        val model = main.kept(ReviewModel(service, activity, friends, "r-ana")).also { it.load() }
        assertNull(model.now.thread)
        assertFalse(model.now.gone)
        assertEquals(Old.Offline, model.now.old)
    }

    @Test fun `your reply shows once the database has it`() = opened { model ->
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("answer")) hold.await() }
        var came: Outcome? = null
        main.launch { came = model.answer("  Me too. ") }
        assertEquals(2, model.said.size)
        hold.complete(Unit)
        until { came != null }
        assertEquals(Outcome.Saved, came)
        assertEquals("Me too.", model.said.last())
    }

    @Test fun `one that didn't go up says why, and isn't there`() = opened { model ->
        service.refusesReplies = "review_reply_rate_limit"
        assertEquals(Outcome.Failed("You've written a lot of replies today. Try again tomorrow."), model.answer("Me too."))
        assertEquals(2, model.said.size)
        service.before = { if (it.startsWith("answer")) throw lost }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), model.answer("Me too."))
    }

    @Test fun `answering one that was taken down finds it gone`() = opened { model ->
        service.reviewed = emptyList()
        assertEquals(Outcome.Failed("That review isn't there anymore."), model.answer("Me too."))
        assertTrue(model.now.gone)
    }

    @Test fun `a deleted reply goes, and one that wasn't stays`() = opened { model ->
        service.before = { if (it.startsWith("removeReply")) throw lost }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), model.remove("a1"))
        assertEquals(2, model.said.size)
        service.before = {}
        assertEquals(Outcome.Saved, model.remove("a1"))
        assertEquals(listOf("Same here."), model.said)
    }

    @Test fun `a report goes with its reason`() = opened { model ->
        assertEquals(Outcome.Saved, model.report("a1", ReportReason.entries.first(), "It's an ad."))
        assertTrue(service.asked.last().startsWith("reportReply a1 ${ReportReason.entries.first().key}"))
        service.before = { throw lost }
        assertEquals(Outcome.Failed("Couldn't send the report. Try again."), model.report("a1", ReportReason.entries.first(), ""))
    }

    @Test fun `whoever you block goes at once, with their replies or their review`() = opened { model ->
        assertEquals(Outcome.Saved, friends.block(service.somebody("leo")))
        assertEquals(listOf("Same here."), model.said)
        assertEquals(Outcome.Saved, friends.block(service.somebody("ana")))
        assertNull(model.now.thread)
        assertTrue(model.now.gone)
    }

    @Test fun `an older answer never comes in after a newer one`() = opened { model ->
        val hold = CompletableDeferred<Unit>()
        service.after = { if (it == "review") hold.await() }
        var done = 0
        main.launch { model.load(); done++ }
        service.after = {}
        main.launch { model.answer("Me too."); done++ }
        hold.complete(Unit)
        until { done == 2 }
        assertEquals(3, model.said.size)
    }
}
