package live.bookworms.app.book

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.CoverOption
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CoverGrid
import live.bookworms.app.design.CoverShape
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.Hint
import live.bookworms.app.design.LocalPhotos
import live.bookworms.app.design.PhonePhotos
import live.bookworms.app.design.PickedPhoto
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.coverWidth
import live.bookworms.app.design.keepCover
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.design.small
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Outcome
import live.bookworms.app.search.authors
import live.bookworms.app.search.yours
import live.bookworms.rules.UploadedCovers

/** The covers there are for a book, which [ask] gets. It lives with the page under the sheet, so they're there after the phone turned. */
class CoverModel(private val ask: suspend () -> List<CoverOption>) : ViewModel() {
    var options by mutableStateOf<List<CoverOption>?>(null)
        private set
    var problem by mutableStateOf<String?>(null)
        private set
    private var job: Job? = null

    fun load() {
        if (job?.isActive == true || options != null) return
        problem = null
        job = viewModelScope.launch {
            try {
                options = ask()
            } catch (e: BackendError) {
                problem = if (e.isOffline) BookActions.OFFLINE else "Open Library didn't answer. Try again in a minute."
            }
        }
    }

    /** The sheet is gone. The next one asks anew: what's current may be another one by then. */
    fun left() {
        job?.cancel()
        options = null
        problem = null
    }
}

/**
 * Chooses what your copy of a book shows: an edition's cover, or a picture of yours. [pick] gets the
 * cover you tapped, or null for the book's own, and the sheet goes at once. With a picture it stays
 * until that is saved.
 */
@Composable
fun CoverSheet(row: ShelfRow, actions: BookActions, pick: (coverUrl: String?) -> Unit, close: () -> Unit) {
    val covers = viewModel(key = "covers of ${row.id}") { CoverModel { actions.coverOptions(row.bookId) } }
    LaunchedEffect(covers) { covers.load() }
    val sending = rememberSaving("own cover of ${row.id}")
    val context = LocalContext.current.applicationContext
    val photos = LocalPhotos.current ?: remember(context) { PhonePhotos(context, size = UploadedCovers::fit) }
    val gallery = rememberLauncherForActivityResult(PickVisualMedia()) { picture ->
        if (picture != null) sending.run {
            var photo: PickedPhoto? = null
            actions.uploadCover(row, { photos.open(picture)?.also { photo = it }?.jpeg }) { address ->
                // It's here already, so it needn't be loaded to be shown.
                photo?.let { keepCover(context, address, it.image) }
            }
        }
    }
    var picked by remember { mutableStateOf(false) }
    val free = !sending.busy && !picked
    val take = { coverUrl: String? ->
        picked = true
        pick(coverUrl)
    }
    val gone = {
        covers.left()
        sending.left(actions.notes::show)
        close()
    }
    AppSheet("Choose cover art", gone, done = picked || sending.done(false), full = true) {
        Hint("Show off the edition you own. Your pick appears in your library, on your profile and in what friends see you reading.")
        FormPart("A photo of your copy, or art for an edition that isn't listed. Friends see it too; clubs keep the standard cover.", (sending.answer as? Outcome.Failed)?.words) {
            PillButton(
                if (sending.busy) "Uploading…" else "Upload your own", { gallery.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly)) },
                Modifier.fillMaxWidth(), PillKind.Secondary, enabled = free,
                icon = {
                    if (sending.busy) CircularProgressIndicator(Modifier.size(20.dp), color = Theme.colors.ink, strokeWidth = 2.5.dp) else TextIcon(R.drawable.picture, 20.dp, Theme.colors.ink)
                },
            )
        }
        if (row.ownCoverUrl != null) TextButton("Go back to the standard cover", { take(null) }, enabled = free, color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        Editions(covers, row.book.title, row.book.authors.firstOrNull(), { it.current }, free, take)
    }
}

/** The editions of a book with a cover. The [current] one can't be picked. */
@Composable
internal fun Editions(covers: CoverModel, title: String, author: String?, current: (CoverOption) -> Boolean, free: Boolean, pick: (coverUrl: String) -> Unit) {
    val options = covers.options
    val problem = covers.problem
    when {
        problem != null -> Column {
            Hint(problem, Modifier.semantics { liveRegion = LiveRegionMode.Polite })
            TextButton("Try again", covers::load, color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        }
        options == null -> Waiting("Looking for covers")
        options.isEmpty() -> Hint("Open Library doesn't list other editions of this book with covers.")
        else -> CoverGrid(options, coverWidth(), { it.coverUrl }) { Edition(title, author, it, current(it), free) { pick(it.coverUrl) } }
    }
}

/** One edition's cover, and what's known of it. */
@Composable
private fun Edition(title: String, author: String?, option: CoverOption, current: Boolean, free: Boolean, pick: () -> Unit) {
    val word = if (current) "Current" else if (option.recommended) "Suggested" else null
    CoverTap(listOfNotNull(word, option.says()).joinToString(), pick, enabled = free && !current, tap = "Use this cover") {
        BookCover(
            title, author, option.coverUrl,
            if (current) Modifier.border(2.5.dp, Theme.colors.accent, CoverShape) else Modifier, small = true,
        )
        Column(Modifier.padding(top = 6.dp)) {
            if (word != null) Text(word, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
            Text(option.says(), color = Theme.colors.inkMuted, style = Theme.footnote)
        }
    }
}
