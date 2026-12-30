package live.bookworms.app.settings

import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.AccountBackend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Profile
import live.bookworms.app.data.ProfileChanges
import live.bookworms.app.data.UsernameTaken
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.rules.FavoriteGenres
import live.bookworms.rules.Usernames

/**
 * What you say about yourself, as you type it. Your name, bio and genres save by themselves once
 * you stop, or leave. A new username waits for Save, because a half-typed one is somebody's too,
 * and your name and bio wait with it, so Discard means all you typed.
 * [settings] knows what's saved, and [saved] tells the rest of the app.
 */
class ProfileModel(private val backend: AccountBackend, private val settings: SettingsModel, private val notes: Notes, private val saved: (Profile) -> Unit) : ViewModel() {
    val name = TextFieldState()
    val username = TextFieldState()
    val bio = TextFieldState()

    /** What your account has. What differs from it is yet to be saved. */
    private var had by mutableStateOf<Profile?>(null)
    private var genresNow by mutableStateOf<List<String>?>(null)
    private val picked = MutableStateFlow<List<String>?>(null)

    /** Null until they're known. */
    val genres: StateFlow<List<String>?> = picked.asStateFlow()

    private val wrong = MutableStateFlow<String?>(null)
    val problem: StateFlow<String?> = wrong.asStateFlow()

    /** What the fields said when somebody last looked. */
    private var seen = listOf(username, name, bio).associateWith { "" }

    private fun put(field: TextFieldState, words: String) {
        field.setTextAndPlaceCursorAtEnd(words)
        seen = seen + (field to words)
    }

    /** The last try didn't work. */
    private var failed by mutableStateOf(false)

    /** Something stays unsaved until you tap Save. */
    val waits by derivedStateOf { newUsername() != null || failed }

    /** Your genres couldn't be saved, and stay to be tried again. */
    val genresWait by derivedStateOf { failed && genresNow != had?.genres }

    private var waiting: Job? = null
    private var saving = false
    private val turn = Mutex()

    init {
        viewModelScope.launch { settings.now.collect { it?.let { mine -> knows(mine.profile) } } }
    }

    private fun knows(fresh: Profile) {
        val before = had
        fun fill(field: TextFieldState, was: String?, now: String) {
            // Only what you left as it was.
            if (field.text.toString() == was.orEmpty() && was != now) put(field, now)
        }
        fill(name, before?.displayName, fresh.displayName)
        fill(username, before?.username, fresh.username)
        fill(bio, before?.bio, fresh.bio.orEmpty())
        if (genresNow == before?.genres) show(fresh.genres)
        had = fresh
    }

    private fun show(genres: List<String>) {
        genresNow = genres
        picked.value = genres
    }

    private fun newUsername(): String? = had?.let { known -> Usernames.clean(username.text.toString()).takeIf { it != known.username } }

    /** What's to save: [all] of it, or what does so by itself. Null when that's nothing. */
    private fun changes(all: Boolean): ProfileChanges? {
        val known = had ?: return null
        val username = newUsername()
        val typed = all || username == null
        return ProfileChanges(
            username = username.takeIf { all },
            displayName = name.text.trim().toString().takeIf { typed && it.isNotEmpty() && it != known.displayName },
            bio = bio.text.trim().toString().takeIf { typed && it != known.bio.orEmpty() },
            genres = genresNow?.takeIf { it != known.genres },
        ).takeIf { it != ProfileChanges() }
    }

    /** With every letter, and also when the page comes up, which changes nothing. */
    fun typed() {
        val now = seen.mapValues { (field, _) -> field.text.toString() }
        if (had == null || now == seen) return
        seen = now
        wrong.value = null
        soon(700)
    }

    private fun soon(ms: Long) {
        waiting?.cancel()
        waiting = viewModelScope.launch {
            delay(ms)
            waiting = null
            if (name.text.isBlank()) wrong.value = Usernames.problem(name.text.toString(), had?.username.orEmpty())
            send(all = false)
        }
    }

    /** Takes one off, or adds it when there's room. */
    fun pick(genre: String) {
        val now = genresNow ?: return
        val without = now.filterNot { it.equals(genre, ignoreCase = true) }
        val next = if (without.size < now.size) without else FavoriteGenres.of(now + genre)
        if (next == now) return
        show(next)
        soon(400)
    }

    /** One of your own words. False when it can't be added. */
    fun add(typed: String): Boolean {
        val genre = FavoriteGenres.of(listOf(typed)).firstOrNull() ?: return false
        val now = genresNow ?: return false
        if (now.any { it.equals(genre, ignoreCase = true) }) return true
        if (now.size >= FavoriteGenres.MOST) return false
        pick(genre)
        return true
    }

    /** All of it, a new username too. */
    suspend fun save(): Outcome {
        val known = had ?: return Outcome.Busy
        if (!saving) Usernames.problem(name.text.toString(), newUsername() ?: known.username)?.let {
            wrong.value = it
            return Outcome.Failed(it)
        }
        return now(all = true)
    }

    /** Tries your genres again, from their own page. A new username stays where it's typed. */
    suspend fun saveGenres(): Outcome = now(all = false)

    private suspend fun now(all: Boolean): Outcome {
        if (saving) return Outcome.Busy
        saving = true
        waiting?.cancel()
        waiting = null
        // The words are told where they're seen, or in a note.
        return viewModelScope.outlasting(null) {
            try {
                send(all)
            } finally {
                saving = false
            }
        }
    }

    private suspend fun send(all: Boolean): Outcome = turn.withLock {
        val change = changes(all)
        if (change == null) {
            if (newUsername() == null) failed = false
            return Outcome.Saved
        }
        try {
            backend.saveProfile(change)
        } catch (_: UsernameTaken) {
            return fail("That username is taken.")
        } catch (e: BackendError) {
            // It may be saved all the same.
            if (!e.isUnsure || !change.saved()) return fail(if (change == ProfileChanges(genres = change.genres)) "Couldn't save your genres." else "Couldn't save your profile.", again = true)
        }
        failed = false
        if (name.text.isNotBlank()) wrong.value = null
        val fresh = change.on(checkNotNull(had))
        if (change.username != null && Usernames.clean(username.text.toString()) == change.username) put(username, change.username)
        had = fresh
        settings.saw(change)
        saved(fresh)
        Outcome.Saved
    }

    private suspend fun ProfileChanges.saved(): Boolean = try {
        backend.profile().let { on(it) == it }
    } catch (_: BackendError) {
        false
    }

    private fun fail(words: String, again: Boolean = false): Outcome {
        failed = true
        val here = if (again) "$words Tap Save to try again." else words
        wrong.value = here
        if (wrong.subscriptionCount.value == 0) notes.show(if (again) "$words Open Settings to try again." else words)
        return Outcome.Failed(here)
    }

    /** You leave the page. What saves by itself does now, and an emptied name is as it was. */
    fun left() {
        val known = had ?: return
        if (name.text.isBlank()) {
            put(name, known.displayName)
            wrong.value = null
        }
        if (waiting?.isActive != true) return
        waiting?.cancel()
        waiting = null
        viewModelScope.launch { send(all = false) }
    }

    /** What you typed since goes. */
    fun discard() {
        val known = had ?: return
        waiting?.cancel()
        waiting = null
        failed = false
        wrong.value = null
        put(name, known.displayName)
        put(username, known.username)
        put(bio, known.bio.orEmpty())
        show(known.genres)
    }

    /** What's typed and not saved, for when Android closes the app. */
    internal fun kept(): ArrayList<String?> = changes(all = true).let { arrayListOf(it?.username, it?.displayName, it?.bio) }

    internal fun back(kept: List<String?>) {
        val fields = listOf(username, name, bio)
        kept.forEachIndexed { i, words -> if (words != null) fields[i].setTextAndPlaceCursorAtEnd(words) }
        typed()
    }
}
