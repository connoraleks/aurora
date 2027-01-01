package live.bookworms.app.data

import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import live.bookworms.rules.Borrowing
import live.bookworms.rules.FreeToSend
import live.bookworms.rules.FriendCopy
import live.bookworms.rules.Lending
import live.bookworms.rules.MyCopy

/** Lending, at the database: the same questions and changes as the iPhone app's. */
internal class SupabaseLending(private val door: SupabaseDoor) : LendingBackend {
    /** A row that can't be read is left out alone. None of them is not "nothing there". */
    private suspend fun <T> rows(name: String, vararg params: Pair<String, JsonElement>, read: (JsonArray) -> List<T>): List<T> = door.signedIn {
        val rows = door.rows(door.call(name, *params))
        read(rows).also { if (it.isEmpty() && rows.isNotEmpty()) throw door.unreadable("rows", "No row could be read") }
    }

    override suspend fun myLending(): List<MyCopy> = rows("my_lending", read = MyCopy::all)
    override suspend fun myBorrowing(): List<Borrowing> = rows("my_borrowing", read = Borrowing::all)
    override suspend fun friendsLending(bookId: String?): List<FriendCopy> = rows("friends_lending", "p_book" to JsonPrimitive(bookId), read = FriendCopy::all)
    override suspend fun freeToShare(): List<FreeToSend> = rows("free_to_share", "p_limit" to JsonPrimitive(FREE), read = FreeToSend::all)

    /** What the database turns down is said in its own words. */
    private suspend fun change(name: String, vararg params: Pair<String, JsonElement>): String = door.signedIn {
        try {
            door.call(name, *params)
        } catch (e: PostgrestRestException) {
            throw BackendError(e.statusCode, e.code.orEmpty(), "The loan wasn't changed", forReader = Lending.says(e.error, e.hint))
        }
    }

    override suspend fun setLending(copyId: String, on: Boolean, remindDays: Int?, note: String?) {
        // What isn't given is said too: left out, it would be four weeks.
        change("set_lending", "p_user_book" to JsonPrimitive(copyId), "p_on" to JsonPrimitive(on), "p_remind_days" to JsonPrimitive(remindDays), "p_note" to JsonPrimitive(note))
    }

    override suspend fun readyToLend(copyId: String) {
        change("ready_to_lend", "p_user_book" to JsonPrimitive(copyId))
    }

    override suspend fun answerLoan(requestId: String, lend: Boolean) {
        change("answer_loan_request", "p_loan" to JsonPrimitive(requestId), "p_lend" to JsonPrimitive(lend))
    }

    override suspend fun undoNotNow(requestId: String) {
        change("undo_loan_not_now", "p_loan" to JsonPrimitive(requestId))
    }

    override suspend fun askForBack(loanId: String, note: String?) {
        change("ask_for_book_back", "p_loan" to JsonPrimitive(loanId), "p_note" to JsonPrimitive(note))
    }

    override suspend fun returnLoan(loanId: String) {
        change("return_loan", "p_loan" to JsonPrimitive(loanId))
    }

    override suspend fun keepLonger(loanId: String) {
        change("keep_loan_longer", "p_loan" to JsonPrimitive(loanId))
    }

    override suspend fun askToBorrow(copyId: String, message: String?): String {
        val answer = change("ask_to_borrow", "p_user_book" to JsonPrimitive(copyId), "p_message" to JsonPrimitive(message))
        return door.asked { door.json.parseToJsonElement(answer).jsonPrimitive.contentOrNull ?: throw door.unreadable("Loan", "A request was made without an id") }
    }

    override suspend fun cancelLoan(requestId: String) {
        change("cancel_loan_request", "p_loan" to JsonPrimitive(requestId))
    }

    private companion object {
        /** As many free books as the iPhone app shows. */
        const val FREE = 12
    }
}
