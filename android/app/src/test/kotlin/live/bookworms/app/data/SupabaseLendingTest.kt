package live.bookworms.app.data

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Borrowing
import live.bookworms.rules.CopyState
import live.bookworms.rules.FreeToSend
import live.bookworms.rules.FriendCopy
import live.bookworms.rules.Loan
import live.bookworms.rules.LoanRequest
import live.bookworms.rules.MyCopy
import live.bookworms.rules.Person
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Waiter
import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and says about lending, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseLendingTest {
    @get:Rule val folder = TemporaryFolder()

    private val service = PretendService()

    private suspend fun signedIn(): SupabaseBackend {
        service.answer("token?grant_type=password", PretendService.session())
        val backend = SupabaseBackend(
            url = "https://made-up.supabase.co", key = "sb_publishable_made_up", folder = folder.root, keys = TestKeys(),
            engine = service.engine, open = {}, languages = { "en-US" }, followsTheApp = false,
        )
        backend.signIn("sam@example.com", "password1")
        withTimeout(5_000) { backend.session.first { it is Session.SignedIn } }
        return backend
    }

    private suspend fun failure(work: suspend () -> Unit): BackendError {
        try {
            work()
        } catch (e: BackendError) {
            return e
        }
        fail("It should have failed")
        error("")
    }

    private fun json(text: String) = Json.parseToJsonElement(text)
    private fun told(name: String) = service.asked("POST /rest/v1/rpc/$name").map { json(it.body) }
    private fun answers(name: String, body: String, status: Int = 200) = service.answer("POST /rest/v1/rpc/$name", body, status)

    private val salt = """{"id":"salt","title":"The Salt Road","authors":["Ines Duarte"],"cover_url":"https://covers.example/salt.jpg","comic":false}"""
    private val ana = """{"id":"ana","username":"ana_reads","display_name":"Ana","avatar_url":null}"""
    private val road = SpaceBook("salt", "The Salt Road", listOf("Ines Duarte"), "https://covers.example/salt.jpg")
    private val at = "2026-12-24T10:00:00+00:00"
    private val friend = Person("ana", "ana_reads", "Ana")

    @Test fun `reads what you lend`() = runBlocking {
        val backend = signedIn()
        answers("my_lending", """[{"user_book_id":"c1","book":$salt,"on":true,"remind_days":14,"note":"Signed","kept":false,"loan":{"id":"l1","person":$ana,"lent_at":"$at","due_on":"2027-01-09","asked_back":true,"percent":34.25},"waiting":[{"id":"r1","person":null,"asked_at":"$at","message":"Please"}]},{"user_book_id":"broken"}]""")
        assertEquals(listOf(MyCopy("c1", road, true, 14, "Signed", false, Loan("l1", friend, "2027-01-09", true, 34.25), listOf(LoanRequest("r1", null, at, "Please")))), backend.myLending())
        assertEquals(listOf(json("{}")), told("my_lending"))
        answers("my_lending", "[]")
        assertEquals(emptyList<MyCopy>(), backend.myLending())
    }

    @Test fun `reads what you borrow`() = runBlocking {
        val backend = signedIn()
        answers("my_borrowing", """[{"id":"l2","status":"lent","user_book_id":"c2","owner":$ana,"book":$salt,"my_book_id":"mine","asked_at":"$at","lent_at":"$at","due_on":"2027-01-09","asked_back":true,"ask_back_note":"No rush","note":"Signed","place":null,"out":true}]""")
        assertEquals(listOf(Borrowing("l2", true, "c2", friend, road, "mine", "2027-01-09", true, "No rush", "Signed")), backend.myBorrowing())
    }

    @Test fun `reads what friends would lend, all of it or one book's`() = runBlocking {
        val backend = signedIn()
        answers("friends_lending", """[{"user_book_id":"c3","owner":$ana,"book":$salt,"state":"out","remind_days":28,"due_on":"2027-01-06","with_me":false,"holder":$ana,"percent":62,"waiting":[{"person":null,"me":true,"asked_at":"$at"}],"my_request":"r9","not_now":false}]""")
        assertEquals(listOf(FriendCopy("c3", friend, road, CopyState.Out, 28, "2027-01-06", false, friend, 62.0, listOf(Waiter(null, true, at)), "r9", false)), backend.friendsLending(null))
        backend.friendsLending("salt")
        assertEquals(listOf(json("""{"p_book":null}"""), json("""{"p_book":"salt"}""")), told("friends_lending"))
    }

    @Test fun `reads what's free to send`() = runBlocking {
        val backend = signedIn()
        answers("free_to_share", """[{"id":"salt","title":"The Salt Road","authors":["Ines Duarte"],"cover_url":"https://covers.example/salt.jpg","ebook":true,"audiobook":false,"mine":true}]""")
        assertEquals(listOf(FreeToSend(road, ebook = true, audiobook = false)), backend.freeToShare())
        assertEquals(listOf(json("""{"p_limit":12}""")), told("free_to_share"))
    }

    @Test fun `what can't be read at all isn't nothing`() = runBlocking {
        val backend = signedIn()
        val asks = mapOf<String, suspend () -> Unit>("my_lending" to { backend.myLending() }, "my_borrowing" to { backend.myBorrowing() }, "friends_lending" to { backend.friendsLending(null) }, "free_to_share" to { backend.freeToShare() })
        for ((name, ask) in asks) {
            for (odd in listOf("""[{"x":1}]""", "null", "{}")) {
                answers(name, odd)
                assertEquals("$name $odd", "unreadable", failure(ask).code)
            }
            answers(name, """{"code":"XX000","message":"no"}""", 500)
            assertEquals("XX000", failure(ask).code)
        }
    }

    @Test fun `says what you change`() = runBlocking {
        val backend = signedIn()
        for (name in listOf("set_lending", "ready_to_lend", "answer_loan_request", "undo_loan_not_now", "ask_for_book_back", "return_loan", "cancel_loan_request")) answers(name, "", 204)
        answers("keep_loan_longer", "\"2027-01-23\"")
        answers("ask_to_borrow", "\"new\"")
        backend.setLending("c1", true, 28, "Signed")
        backend.setLending("c1", true, null, null)
        backend.setLending("c1", false, 14, null)
        backend.readyToLend("c1")
        backend.answerLoan("r1", true)
        backend.answerLoan("r2", false)
        backend.undoNotNow("r2")
        backend.askForBack("l1", "No rush")
        backend.askForBack("l1", null)
        backend.returnLoan("l1")
        backend.keepLonger("l2")
        backend.askToBorrow("c3", "Please")
        backend.askToBorrow("c3", null)
        backend.cancelLoan("r9")
        // Left out, no date would be four weeks.
        assertEquals(
            listOf(
                """{"p_user_book":"c1","p_on":true,"p_remind_days":28,"p_note":"Signed"}""", """{"p_user_book":"c1","p_on":true,"p_remind_days":null,"p_note":null}""",
                """{"p_user_book":"c1","p_on":false,"p_remind_days":14,"p_note":null}""",
            ).map(::json),
            told("set_lending"),
        )
        assertEquals(listOf(json("""{"p_user_book":"c1"}""")), told("ready_to_lend"))
        assertEquals(listOf(json("""{"p_loan":"r1","p_lend":true}"""), json("""{"p_loan":"r2","p_lend":false}""")), told("answer_loan_request"))
        assertEquals(listOf(json("""{"p_loan":"r2"}""")), told("undo_loan_not_now"))
        assertEquals(listOf(json("""{"p_loan":"l1","p_note":"No rush"}"""), json("""{"p_loan":"l1","p_note":null}""")), told("ask_for_book_back"))
        assertEquals(listOf(json("""{"p_loan":"l1"}""")), told("return_loan"))
        assertEquals(listOf(json("""{"p_loan":"l2"}""")), told("keep_loan_longer"))
        assertEquals(listOf(json("""{"p_user_book":"c3","p_message":"Please"}"""), json("""{"p_user_book":"c3","p_message":null}""")), told("ask_to_borrow"))
        assertEquals(listOf(json("""{"p_loan":"r9"}""")), told("cancel_loan_request"))
    }

    @Test fun `a no comes in the database's words, and a technical one in ours`() = runBlocking {
        val backend = signedIn()
        suspend fun no(name: String, body: String, status: Int, ask: suspend () -> Unit) = answers(name, body, status).let { failure(ask) }.let { it.code to it.forReader }
        assertEquals("P0001" to "Someone has it now. Mark it as back first.", no("answer_loan_request", """{"code":"P0001","message":"loan_out","hint":"Someone has it now. Mark it as back first."}""", 400) { backend.answerLoan("r1", true) })
        assertEquals("42501" to "That book isn't on the lending shelf any more.", no("ask_to_borrow", """{"code":"42501","message":"loan_not_lending","hint":"That book isn't on the lending shelf any more."}""", 403) { backend.askToBorrow("c3", null) })
        assertEquals("42501" to "That didn't go through. Try again.", no("set_lending", """{"code":"42501","message":"loan_not_yours","hint":null}""", 403) { backend.setLending("c9", true, null, null) })
        assertEquals("XX000" to "That didn't go through. Try again.", no("return_loan", """{"code":"XX000","message":"broken","hint":"relation loans"}""", 500) { backend.returnLoan("l1") })
    }
}
