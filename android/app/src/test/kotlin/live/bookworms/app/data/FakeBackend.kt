package live.bookworms.app.data

import android.net.Uri
import kotlinx.coroutines.flow.MutableStateFlow
import live.bookworms.rules.HeardFrom

/** The service for tests of screens and models: set what it answers, then look at [asked]. */
class FakeBackend(start: Session = Session.SignedOut()) : Backend {
    override val session = MutableStateFlow(start)

    /** Every question, in order, such as "signIn sam@example.com". Passwords and codes stay out of it. */
    val asked = mutableListOf<String>()

    /** Runs before a question is answered. Throw here to fail it, or wait here to hold it up. */
    var before: suspend (question: String) -> Unit = {}

    var method = SignInMethod.Code
    var switchedOn = Providers()
    var hasPassword = false
    var onboarded = true
    var me: Me? = Me("Sam", "sam")
    var books = listOf<ShelfRow>()
    var look = Look()
    var theme: SavedTheme? = null
    var glow = listOf<GlowBook>()

    private suspend fun ask(question: String) {
        asked += question
        before(question)
    }

    fun signedInAs(userId: String = ME, email: String = "sam@example.com") {
        session.value = Session.SignedIn(userId, email, hasPassword)
    }

    override suspend fun signInMethod(email: String): SignInMethod {
        ask("signInMethod $email")
        return method
    }

    override suspend fun signIn(email: String, password: String) {
        ask("signIn $email")
        hasPassword = true
        signedInAs(email = email)
    }

    override suspend fun sendCode(email: String) = ask("sendCode $email")

    override suspend fun verify(email: String, code: String) {
        ask("verify $email")
        signedInAs(email = email)
    }

    override suspend fun setPassword(password: String) {
        ask("setPassword")
        hasPassword = true
        (session.value as? Session.SignedIn)?.let { session.value = it.copy(hasPassword = true) }
    }

    override suspend fun providers(): Providers {
        ask("providers")
        return switchedOn
    }

    override suspend fun openProvider(provider: Provider) = ask("openProvider $provider")

    override suspend fun returned(link: Uri) {
        ask("returned")
        signedInAs()
    }

    override suspend fun signOut() {
        try {
            ask("signOut")
        } catch (_: BackendError) {
            // The phone forgets you all the same.
        }
        session.value = Session.SignedOut()
    }

    override suspend fun isOnboarded(): Boolean {
        ask("isOnboarded")
        return onboarded
    }

    override suspend fun me(): Me? {
        ask("me")
        return me
    }

    override suspend fun completeProfile(username: String, displayName: String) {
        ask("completeProfile $username, $displayName")
        me = Me(displayName, username, me?.avatarUrl)
        onboarded = true
    }

    override suspend fun saveHeardFrom(answer: HeardFrom) = ask("saveHeardFrom ${answer.key}")

    override suspend fun setAvatar(name: String, png: ByteArray) {
        ask("setAvatar $name")
        me = me?.copy(avatarUrl = "https://pictures.example/$name")
    }

    override suspend fun library(): List<ShelfRow> {
        ask("library")
        return books
    }

    override suspend fun look(): Look {
        ask("look")
        return look
    }

    override suspend fun pageTheme(): SavedTheme? {
        ask("pageTheme")
        return theme
    }

    override suspend fun glowBooks(userId: String): List<GlowBook> {
        ask("glowBooks $userId")
        return glow
    }
}
