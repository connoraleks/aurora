package live.bookworms.app.data

import live.bookworms.rules.Trophy
import live.bookworms.rules.Unlock

/** Achievements. The database awards them, and says how far somebody is. */
interface TrophyBackend {
    /** All there are, in their order. Empty when somebody doesn't show you their library. */
    suspend fun trophies(userId: String): List<Trophy>

    /** Has what you reached awarded, and gives all you haven't seen yet. */
    suspend fun newTrophies(): List<Unlock>

    /** Twice is the same as once, as for the next one. */
    suspend fun trophiesSeen()

    /** These stand in front, and no others. */
    suspend fun pinTrophies(keys: List<String>)
}
