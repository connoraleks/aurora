package live.bookworms.app.data

import android.net.Uri
import java.time.Instant
import kotlinx.coroutines.flow.StateFlow
import live.bookworms.rules.HeardFrom

/** Who is signed in on this phone. */
sealed interface Session {
    /** The phone hasn't been read yet. */
    data object Loading : Session

    /** [ended]: the service ended it, not the person. */
    data class SignedOut(val ended: Boolean = false) : Session

    /** [since]: when they joined. */
    data class SignedIn(val userId: String, val email: String?, val hasPassword: Boolean, val since: Instant? = null) : Session
}

enum class SignInMethod { Password, Code }

enum class Provider { Apple, Google }

/** Which of them the service has switched on. */
data class Providers(val apple: Boolean = false, val google: Boolean = false)

/**
 * Everything the app asks the service for. One file talks to Supabase (SupabaseBackend); screens
 * and their models see only this, so they can be tested without it.
 *
 * Whatever goes wrong comes out as a [BackendError] or [UsernameTaken].
 */
interface Backend : BookBackend, FindBackend, LibraryBackend, ShelvesBackend, StacksBackend, StatsBackend, GoalsBackend, PicturesBackend, QuotesBackend, AccountBackend, ThemeBackend, NewsBackend, PeopleBackend, ActivityBackend, TrophyBackend, MyPageBackend, ClubsBackend, ClubCareBackend, ClubBooksBackend, DiscussionBackend, MeetingsBackend, PollsBackend, WishlistsBackend, RoundsBackend, ClubLibraryBackend, ClubGoalsBackend, LeagueBackend, FriendNotesBackend, BuddyReadsBackend, LendingBackend, SharedShelvesBackend, NotificationsBackend, ChatBackend {
    val session: StateFlow<Session>

    /** Whether to ask this address for a password or email it a code. */
    suspend fun signInMethod(email: String): SignInMethod
    suspend fun signIn(email: String, password: String)
    suspend fun sendCode(email: String)
    suspend fun verify(email: String, code: String)
    suspend fun setPassword(password: String)

    suspend fun providers(): Providers

    /** Opens the browser. It comes back to the app with a link for [returned]. */
    suspend fun openProvider(provider: Provider)
    suspend fun returned(link: Uri)

    /** Always ends signed out on this phone, whatever the service answers. */
    suspend fun signOut()

    suspend fun isOnboarded(): Boolean
    suspend fun me(): Me?
    suspend fun completeProfile(username: String, displayName: String)
    suspend fun saveHeardFrom(answer: HeardFrom)

    /** Keeps the picture, or none, points the profile at it and removes older ones. Gives back its address. */
    suspend fun setAvatar(file: OwnPicture?): String?

    /** Your books, the latest change first. */
    suspend fun library(): List<ShelfRow>
}

/** [status] is null when no answer came back at all: no connection, or none in time. */
class BackendError(
    val status: Int?,
    val code: String,
    message: String,
    /** The website's own sentence about it, for the person to read. */
    val forReader: String? = null,
) : Exception(message) {
    val isOffline: Boolean get() = status == null

    /** Nobody knows whether it was done: no answer came, or one that isn't the database's own. */
    val isUnsure: Boolean get() = status == null || status < 400 || status >= 502

    companion object {
        /** The person closed the browser's page, or said no there. */
        const val CANCELED = "canceled"
        const val WEAK_PASSWORD = "weak_password"
        const val SAME_PASSWORD = "same_password"

        /** There's nobody by that account. */
        const val NO_PROFILE = "no_profile"

        /** The copy isn't in your library anymore. */
        const val GONE = "gone"
    }
}

class UsernameTaken : Exception("That username is taken")
