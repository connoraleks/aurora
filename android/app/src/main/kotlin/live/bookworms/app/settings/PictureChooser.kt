package live.bookworms.app.settings

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.PickedPhoto
import live.bookworms.app.design.Saving
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ProfilePicture
import live.bookworms.rules.ReadyPicture
import live.bookworms.rules.StarterPicture

/** What Save would make your picture. */
sealed interface PictureChoice {
    /** Nothing is chosen. */
    data object AsIs : PictureChoice
    class Photo(val photo: PickedPhoto) : PictureChoice
    data object Plate : PictureChoice
    data class Drawing(val name: String) : PictureChoice
}

/**
 * Choosing your picture, and taking it off. It lives with the app, so a photo that's being opened
 * and what's being saved outlast the page, and the photo is still there after the phone turned.
 * [mine] keeps it, and [ask] says which bookplate you have.
 */
class PictureChooser(userId: String, private val notes: Notes, private val ask: suspend () -> Bookplate?, val mine: MyPicture) : Saving() {
    var choice by mutableStateOf<PictureChoice>(PictureChoice.AsIs)
        private set
    private val first = StarterPicture.of(userId).color

    /** Of the drawings. As long as yours is none of them, it's the color your own first picture has. */
    var color by mutableStateOf(first)
        private set

    /** Yours, once it's known. */
    var plate by mutableStateOf<Bookplate?>(null)
        private set
    var opening by mutableStateOf(false)
        private set
    private var unopened by mutableStateOf<String?>(null)

    /** Why the last thing you did here didn't work. */
    val wrong get() = unopened ?: (answer as? Outcome.Failed)?.words

    /** What it is on your account. */
    private var had by mutableStateOf<ProfilePicture>(ProfilePicture.None)

    /** You asked for your bookplate, which your picture may be already, but as it was once. */
    private var afresh by mutableStateOf(false)
    private var open = false
    private val jobs = mutableListOf<Job>()

    /** There's something to save. */
    val changed get() = when (val now = choice) {
        PictureChoice.AsIs -> false
        is PictureChoice.Photo -> true
        PictureChoice.Plate -> had != ProfilePicture.Plate || afresh
        is PictureChoice.Drawing -> had != ProfilePicture.Ready(ReadyPicture(now.name, color))
    }

    /** The sheet is there, for the first time or once more. [url] is your picture now, and [first] a drawing that's picked already. */
    fun comes(url: String?, first: ReadyPicture? = null) {
        shown()
        if (open) return
        open = true
        had = ProfilePicture.of(url)
        (first ?: (had as? ProfilePicture.Ready)?.picture)?.let {
            choice = PictureChoice.Drawing(it.picture)
            color = it.color
        }
        jobs += viewModelScope.launch {
            // Without it there's no button for it.
            plate = try {
                ask()
            } catch (_: BackendError) {
                null
            }
            if (plate != null && choice == PictureChoice.AsIs && had == ProfilePicture.Plate) choice = PictureChoice.Plate
        }
    }

    private var photo: Job? = null

    /** Also instead of a photo that's still being opened. */
    fun take(picked: PictureChoice) {
        photo?.cancel()
        choice = picked
        afresh = picked == PictureChoice.Plate
        unopened = null
        told()
    }

    fun tint(picked: String) {
        color = picked
    }

    /** The photo you tapped, once it's here. */
    fun open(picked: suspend () -> PickedPhoto?) {
        if (opening || busy) return
        opening = true
        unopened = null
        told()
        val job = viewModelScope.launch {
            try {
                when (val it = picked()) {
                    null -> unopened = "Couldn't open that photo. Try another one."
                    else -> choice = PictureChoice.Photo(it)
                }
            } finally {
                opening = false
            }
        }
        photo = job
        jobs += job
    }

    fun save() {
        if (!changed || opening || removing) return
        val now = choice
        val tint = color
        val own = plate
        unopened = null
        run {
            tried("Couldn't save your picture.") {
                when (now) {
                    PictureChoice.AsIs -> {}
                    is PictureChoice.Photo -> mine.keep(now.photo)
                    PictureChoice.Plate -> mine.keep(checkNotNull(own))
                    is PictureChoice.Drawing -> mine.keep(ReadyPicture(now.name, tint))
                }
            }
        }
    }

    /** The sheet is gone, and with it what was chosen. What's being saved goes on. */
    fun goes() {
        left(notes::show)
        jobs.forEach(Job::cancel)
        jobs.clear()
        open = false
        choice = PictureChoice.AsIs
        color = first
        plate = null
        afresh = false
        unopened = null
    }

    var removing by mutableStateOf(false)
        private set

    /** Why it couldn't be taken off. */
    var stays by mutableStateOf<String?>(null)
        private set
    private var here = false

    fun remove() {
        if (removing || busy) return
        removing = true
        stays = null
        viewModelScope.launch {
            val came = tried("Couldn't remove your picture.") { mine.remove() }
            removing = false
            if (came is Outcome.Failed) if (here) stays = came.words else notes.show(came.words)
        }
    }

    /** Settings is there again. */
    fun back() {
        here = true
    }

    /** You left Settings. */
    fun away() {
        here = false
        stays = null
    }

    private suspend fun tried(failed: String, work: suspend () -> Unit): Outcome = try {
        work()
        Outcome.Saved
    } catch (e: BackendError) {
        Outcome.Failed("$failed ${e.again}")
    }
}
