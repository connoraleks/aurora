package live.bookworms.app.usage

import kotlinx.coroutines.CompletableDeferred

/** Keeps what would have been sent. */
class PretendPost : Post {
    val sent = mutableListOf<Pair<String, String>>()
    val bodies get() = sent.map { it.second }
    var offline = false

    /** Holds an answer up. */
    var wait: CompletableDeferred<Unit>? = null

    override suspend fun send(url: String, type: String, body: String): Boolean {
        if (offline) return false
        sent += url to body
        wait?.await()
        return true
    }
}
