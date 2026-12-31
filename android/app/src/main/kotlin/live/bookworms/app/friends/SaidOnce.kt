package live.bookworms.app.friends

import live.bookworms.app.data.BackendError
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Outcome

/** Puts words of yours up once, also when the answer got lost and you try again. */
internal class SaidOnce {
    /** What went up perhaps: nobody could say. [known] were there before the first try, so a page that has it by now doesn't hide it. */
    private data class Unsure(val place: String, val words: String, val known: Set<String>)

    private var unsure: Unsure? = null

    /**
     * Sends [words] to a [place]. When the answer gets lost they're looked for among [yours] there, by
     * their ids, and [known] are those that were there before. [yours] is null when that can't be asked.
     */
    suspend fun say(place: String, words: String, known: Set<String>, yours: suspend () -> Map<String, String>?, wrong: (BackendError) -> String, send: suspend () -> Unit): Outcome {
        val doubt = unsure?.takeIf { it.place == place && it.words == words }
        val before = doubt?.known ?: known
        suspend fun isThere() = yours()?.any { (id, said) -> said == words && id !in before }
        if (doubt != null) when (isThere()) {
            true -> return Outcome.Saved.also { unsure = null }
            null -> return Outcome.Failed(BookActions.OFFLINE)
            false -> unsure = null
        }
        return try {
            send()
            Outcome.Saved
        } catch (e: BackendError) {
            val there = if (e.isUnsure) isThere() else false
            if (there == null) unsure = Unsure(place, words, before)
            if (there == true) Outcome.Saved else Outcome.Failed(wrong(e))
        }
    }
}
