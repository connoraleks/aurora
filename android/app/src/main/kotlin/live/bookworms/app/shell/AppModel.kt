package live.bookworms.app.shell

import android.os.Bundle
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChangedBy
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.Session
import live.bookworms.app.design.AppThemeStore
import live.bookworms.app.push.Alerts
import live.bookworms.app.push.TappedAlert
import live.bookworms.rules.WebLink

/** Who is in the app, for as long as they are. Their screens' models live in it, and go with it. */
class Account(val userId: String, val email: String?) : ViewModelStoreOwner {
    override val viewModelStore = ViewModelStore()

    /** Compose finds what a screen saved by this, also after Android closed the app and made another account of it. */
    override fun hashCode() = userId.hashCode()
    override fun equals(other: Any?) = this === other
}

/** What the app shows. */
sealed interface Phase {
    /** Not known yet, so no sign-in either. */
    data object Loading : Phase
    data object SignedOut : Phase

    /** [needsSetup]: a new account that hasn't picked a name and username yet. */
    data class SignedIn(val account: Account, val needsSetup: Boolean) : Phase
}

/**
 * From the sign-in to what's on the screen. Somebody signing in gets their look and place back
 * first. When they sign out, or the service ends it, nothing of theirs is left on the phone by the
 * time the sign-in screen shows.
 */
class AppModel(
    private val backend: Backend,
    private val themes: AppThemeStore,
    private val copies: SavedCopies,
    private val kept: SavedStateHandle = SavedStateHandle(),
    /** Every picture kept on the phone: covers say what somebody reads. */
    private val forgetPictures: suspend () -> Unit = {},
    /** Who is in, for the usage stats, or null when nobody is. */
    private val tell: (Session.SignedIn?) -> Unit = {},
    private val alerts: Alerts? = null,
) : ViewModel() {
    val places = Places.of(kept.get<Bundle>(PLACES))

    private val now = MutableStateFlow<Phase>(Phase.Loading)
    val phase: StateFlow<Phase> = now.asStateFlow()

    init {
        kept.setSavedStateProvider(PLACES) { places.save() }
        viewModelScope.launch {
            // The same person with a password now, say, is no news.
            backend.session.distinctUntilChangedBy { (it as? Session.SignedIn)?.userId ?: it::class }.collectLatest { session ->
                when (session) {
                    Session.Loading -> {}
                    is Session.SignedOut -> withContext(NonCancellable) { leave() }
                    is Session.SignedIn -> enter(session)
                }
            }
        }
    }

    private suspend fun enter(session: Session.SignedIn) = coroutineScope {
        val userId = session.userId
        close()
        tell(session)
        alerts?.entered(userId)
        places.restore(userId)
        themes.restore(userId)
        launch { themes.refresh(userId) }
        now.value = Phase.SignedIn(Account(userId, session.email), needsSetup = !isSetUp(userId))
        lead()
    }

    /** To the page a tapped link names, once you're in. False when the app has no page for that [address]. */
    fun follow(address: String): Boolean {
        if (WebLink.of(address) == null) return false
        kept[LINK] = address
        lead()
        return true
    }

    /** To what a tapped [alert] is about, once the person it was for is in. */
    fun follow(alert: TappedAlert) {
        kept[ALERT] = arrayOf(alert.reader, alert.kind, alert.path)
        lead()
    }

    /** To what waits, if you're far enough in to see it. */
    private fun lead() {
        val (account, needsSetup) = now.value as? Phase.SignedIn ?: return
        if (needsSetup) return
        kept.remove<String>(LINK)?.let(WebLink::of)?.let(places::follow)
        kept.remove<Array<String?>>(ALERT)?.let { (reader, kind, path) -> if (reader == account.userId) places.tapped = TappedAlert(kind.orEmpty(), path, reader) }
    }

    private suspend fun leave() {
        close()
        tell(null)
        alerts?.left()
        places.forget()
        themes.clear()
        copies.clear()
        forgetPictures()
        now.value = Phase.SignedOut
    }

    /** The last person's screens go, and what they were still asking for with them. */
    private fun close() {
        val before = now.value as? Phase.SignedIn
        now.value = Phase.Loading
        before?.account?.viewModelStore?.clear()
    }

    /** Remembered once it's so. When it can't be asked the app opens all the same, and asks next time. */
    private suspend fun isSetUp(userId: String): Boolean {
        if (copies.read(userId, SET_UP, Boolean.serializer()) == true) return true
        val done = try {
            backend.isOnboarded()
        } catch (_: BackendError) {
            return true
        }
        if (done) copies.write(userId, SET_UP, Boolean.serializer(), true)
        return done
    }

    /** They've picked a name and username. */
    fun setUp() {
        val before = now.value as? Phase.SignedIn ?: return
        now.update { if (it === before) before.copy(needsSetup = false) else it }
        lead()
        viewModelScope.launch { copies.write(before.account.userId, SET_UP, Boolean.serializer(), true) }
    }

    fun signOut() {
        viewModelScope.launch {
            // Also when the app closes while the phone is taken off the list.
            withContext(NonCancellable) {
                alerts?.leaving()
                backend.signOut()
            }
        }
    }

    override fun onCleared() {
        (now.value as? Phase.SignedIn)?.account?.viewModelStore?.clear()
    }

    private companion object {
        const val PLACES = "places"
        const val LINK = "link"
        const val ALERT = "alert"
        const val SET_UP = "onboarded"
    }
}
