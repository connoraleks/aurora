package live.bookworms.app.friends

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.PeopleBackend
import live.bookworms.app.search.Looking
import live.bookworms.rules.Friends
import live.bookworms.rules.Person
import live.bookworms.rules.SearchMatch

/** Who goes by [words]. While they're looked for, those from before who fit them too. */
data class FoundPeople(val words: String = "", val people: List<Person> = emptyList(), val are: Looking = Looking.Idle)

/** Looks for other readers a moment after you stop typing. */
class PeopleModel(private val backend: PeopleBackend) : ViewModel() {
    private val now = MutableStateFlow(FoundPeople())
    val found: StateFlow<FoundPeople> = now.asStateFlow()

    private var asking: Job? = null

    /** [text] is in the box. */
    fun look(text: String) {
        val words = text.trim()
        if (words == now.value.words) return
        ask(words)
    }

    /** Once more, when it didn't work. */
    fun again() = ask(now.value.words)

    /** Typing on calls it off, so an answer is always to the words that are there. */
    private fun ask(words: String) {
        asking?.cancel()
        if (words.length < SearchMatch.MIN_QUERY) {
            now.value = FoundPeople(words)
            return
        }
        now.update { FoundPeople(words, Friends.match(it.people, words), Looking.Loading) }
        asking = viewModelScope.launch {
            delay(300.milliseconds)
            now.value = try {
                FoundPeople(words, backend.findPeople(words), Looking.Done)
            } catch (_: BackendError) {
                FoundPeople(words, are = Looking.Failed)
            }
        }
    }
}
