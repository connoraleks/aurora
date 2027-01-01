package live.bookworms.app.clubs

import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Saving
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.keptAsText
import live.bookworms.app.friends.Ticks
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.unlessOffline
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.share.PlainLink
import live.bookworms.app.share.SharePictureSheet
import live.bookworms.rules.ClubShare
import live.bookworms.rules.ClubShowing
import live.bookworms.rules.Moment
import live.bookworms.rules.WebLinks

/** What came of asking for a club's link. */
internal sealed interface Handed {
    data class Picture(val moment: Moment.ClubShowing) : Handed
    data class Failed(val words: String) : Handed

    /** You aren't in the club anymore, which is said already. */
    data object Nothing : Handed
}

/** What a club shows who isn't in it, and whether you may share that. It's asked each time, and never kept on the phone. */
class ShowingModel(private val backend: Backend, private val club: ClubModel, val clubId: String) : ViewModel() {
    private data class Said(val showing: ClubShowing? = null, val at: Long = 0)

    private val said = MutableStateFlow(Said())

    /** Null while it isn't known, and once you're out of the club. */
    val showing: StateFlow<ClubShowing?> = said.map { it.showing }.stateIn(viewModelScope, SharingStarted.Eagerly, null)

    init {
        viewModelScope.launch { club.page.map { it.gone }.distinctUntilChanged().collect { gone -> if (gone) said.value = Said() } }
    }

    /** Each time a page with Share comes up. What was known stays when it can't be asked. */
    suspend fun load() = viewModelScope.launch {
        val at = Ticks.next()
        val answer = try {
            backend.clubShowing(clubId)
        } catch (_: BackendError) {
            return@launch
        }
        said.update { if (at < it.at || club.page.value.gone) it else Said(answer, at) }
    }.join()

    /** Asks again when the page with Share, the vote's or that of the club's books, has [books] for it while this says it hasn't, or the other way around. */
    suspend fun agrees(onVote: Boolean, books: Boolean) {
        val now = said.value.showing ?: return
        // An open vote is what's shared, whatever is up next.
        if (if (now.toVote == onVote) now.books.isNotEmpty() != books else onVote) load()
    }

    /** A link of what the club named [club] is choosing from or has [upNext]. Asked for twice it's the same one. */
    internal suspend fun share(club: String, upNext: Boolean): Handed = try {
        Handed.Picture(Moment.ClubShowing(clubId, club, upNext, backend.shareClubLink(clubId)))
    } catch (e: BackendError) {
        if (e.code != ClubCareBackend.NOT_YOURS) Handed.Failed(ClubShare.PROBLEM.unlessOffline(e))
        else {
            // Somebody switched it off, you don't run the club anymore, or you aren't in it.
            this.club.load()
            load()
            if (this.club.page.value.gone) Handed.Nothing else Handed.Failed(ClubShare.NOT_ALLOWED)
        }
    }
}

/** A link on its way, and the picture it came with. */
internal class Sharing : Saving() {
    var came: Moment.ClubShowing? = null
        private set

    fun into(work: suspend () -> Handed) = run {
        when (val made = work()) {
            is Handed.Picture -> Outcome.Saved.also { came = made.moment }
            is Handed.Failed -> Outcome.Failed(made.words)
            Handed.Nothing -> Outcome.Busy
        }
    }
}

/**
 * Share, for a page that has it [onVote] or else for what's up next, with what opens over the page. [books]: whether
 * it lists any to share, null while that isn't known or it isn't the page's to say. Null while there's nothing to share, or you may not.
 */
@Composable
internal fun sharing(model: ShowingModel, club: String?, onVote: Boolean, books: Boolean?, studio: PictureStudio): (@Composable () -> Unit)? {
    val showing by model.showing.collectAsStateWithLifecycle()
    val asking = viewModel(key = "share from the ${if (onVote) "vote" else "books"} of ${model.clubId}") { Sharing() }
    var open by rememberSaveable(stateSaver = keptAsText<Moment.ClubShowing?>()) { mutableStateOf(null) }
    LaunchedEffect(books) { if (books != null) model.agrees(onVote, books) }
    // Turning the phone, it's back before the link is. Gone somewhere else, nobody waits for it.
    DisposableEffect(asking) {
        asking.shown()
        onDispose { asking.left {} }
    }
    LaunchedEffect(asking.answer) {
        if (asking.answer != Outcome.Saved) return@LaunchedEffect
        open = asking.came
        asking.told()
    }
    (asking.answer as? Outcome.Failed)?.let { Problem(it.words) { asking.told() } }
    if (club == null) return null
    open?.let { SharePictureSheet(it, studio, below = { PlainLink(ClubShare.LINK_PROMPT, ClubShare.LINK, WebLinks.join(it.code)) }) { open = null } }
    if (showing?.shares(onVote) != true) return null
    return { SmallPill(ClubShare.BUTTON, { asking.into { model.share(club, !onVote) } }, icon = R.drawable.share, enabled = !asking.busy) }
}
