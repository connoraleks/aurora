package live.bookworms.app.friends

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.rules.BookGift

/** How a friend's book can be sent to them, as far as it's known. */
internal sealed interface GiftWays {
    data object Asking : GiftWays

    /** No printed edition of it is known. */
    data object None : GiftWays

    /** They took it off their list, or you aren't friends anymore. */
    data object Gone : GiftWays

    data object Failed : GiftWays

    data class Ready(val gift: BookGift) : GiftWays
}

/** What a friend's books cost a question to another service, so it's asked about the one whose menu you open. Nobody hears of it, and nothing is saved. */
internal class Gifts(private val scope: CoroutineScope, private val ask: suspend (bookId: String) -> BookGift?) {
    private val known = MutableStateFlow<Map<String, GiftWays>>(emptyMap())

    /** By the book's id. */
    val ways: StateFlow<Map<String, GiftWays>> = known.asStateFlow()

    /** Once for a book, unless that came to nothing that lasts. */
    fun find(bookId: String) {
        when (known.value[bookId]) {
            GiftWays.Asking, GiftWays.None, is GiftWays.Ready -> return
            GiftWays.Gone, GiftWays.Failed, null -> {}
        }
        known.update { it + (bookId to GiftWays.Asking) }
        scope.launch {
            val found = try {
                val gift = ask(bookId)
                if (gift == null) GiftWays.Gone else gift.shown()?.let(GiftWays::Ready) ?: GiftWays.None
            } catch (_: BackendError) {
                GiftWays.Failed
            }
            known.update { it + (bookId to found) }
        }
    }
}
