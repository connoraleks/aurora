package live.bookworms.app.news

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.NewsBackend
import live.bookworms.rules.AppVersions

/** A newer version, and the [url] to get it from. */
data class NewVersion(val version: String, val url: String)

/** "There's a newer Book Worms" (AppUpdateCheck on the iPhone). */
class UpdateModel(private val backend: NewsBackend, private val phone: ThisPhone, private val now: () -> Instant = Instant::now) : ViewModel() {
    private val newer = MutableStateFlow<NewVersion?>(null)

    /** The newer version there is. */
    val ready: StateFlow<NewVersion?> = newer.asStateFlow()

    /** The version you said "Not now" to. */
    private val declined = MutableStateFlow<String?>(null)

    /** The same, until you say "Not now" to it. */
    val onHome: StateFlow<NewVersion?> = combine(newer, declined) { new, no -> new?.takeIf { it.version != no } }.stateIn(viewModelScope, SharingStarted.Eagerly, null)

    private val old = MutableStateFlow(false)

    /** Things in this copy no longer work. */
    val tooOld: StateFlow<Boolean> = old.asStateFlow()
    private var askedAt: Instant? = null

    /** Whenever the app comes up, but not more than every half hour. */
    suspend fun look() {
        // A copy from a computer is newer than anything there is.
        if (phone.version == null || askedAt?.let { Duration.between(it, now()) < OFTEN } == true) return
        askedAt = now()
        var known = false
        try {
            val latest = backend.newestApp()
            declined.value = phone.declined()
            newer.value = latest?.let { AppVersions.newer(it, phone.version)?.let { version -> NewVersion(version, it.url) } }
            old.value = latest != null && AppVersions.tooOld(latest, phone.version)
            known = true
        } catch (_: BackendError) {
        } finally {
            // Also when you left the app before the answer came.
            if (!known) askedAt = null
        }
    }

    fun notNow() {
        val version = newer.value?.version ?: return
        declined.value = version
        viewModelScope.launch { phone.decline(version) }
    }

    /** Leaves the app as it is until the next look. */
    fun later() {
        old.value = false
    }

    private companion object {
        val OFTEN: Duration = Duration.ofMinutes(30)
    }
}
