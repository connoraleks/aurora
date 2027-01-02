package live.bookworms.app.shelves

import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import java.time.Instant
import live.bookworms.app.data.Cheered
import live.bookworms.app.data.GlowBook
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.rememberGlow
import live.bookworms.app.friends.ActivityStore
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.friends.leaving
import live.bookworms.app.friends.moment
import live.bookworms.app.friends.rememberDraft
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Pickers
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.ShelfViewer
import live.bookworms.rules.WhoSees

/**
 * A shelf on its own page (SharedShelfView on the iPhone), for whoever may open it: whose it is, who can
 * see their library, and who only has its link. Yours is seen by who your [library] says, once that's known.
 * From a reply in Activity it opens [atReplies].
 */
@Composable
internal fun ShelfPage(model: ShelfPageModel, activity: ActivityStore, mine: MyShelves, library: WhoSees?, pickers: Pickers, friends: FriendStore, covers: Boolean, doors: PeopleDoors, atReplies: Boolean, now: () -> Instant = Instant::now, back: () -> Unit) {
    val page by model.page.collectAsStateWithLifecycle()
    val cheering by activity.cheering.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.watch() } }
    val shelf = page.shelf?.let { it.copy(cheers = cheering.over(Cheered.Shelf(it.id), it.cheers, page.at)) }
    val draft = rememberDraft()
    val note = rememberNoteDraft(model.id)
    // One that isn't there takes no reply and no note, so there's nothing to keep.
    val leave = leaving(draft.waits && shelf?.canAnswer == true || shelf?.books.orEmpty().any { note.waits(it.copyId) }, back)
    val scroll = rememberScrollState()
    val first = shelf?.books?.firstOrNull()?.book
    val light = first?.coverUrl?.let { url -> rememberGlow(remember(first) { listOf(GlowBook(first.id, first.title, url)) }) }
    val at = moment(now)
    SubPage(leave, width = 720.dp, scroll = scroll, again = model::load, glow = light) {
        when {
            shelf != null -> {
                page.old?.let { OutOfDate(it, what = "shelf", whose = "this") }
                if (shelf.viewer == ShelfViewer.Owner) OwnShelf(shelf, model, mine, library, pickers, friends, covers, doors, draft, note, scroll, atReplies, at)
                else TheirShelf(shelf, model, activity, pickers, covers, doors, draft, atReplies, at)
            }
            page.gone -> EmptyNote("That shelf isn't there anymore", "It was deleted, or its owner changed who can see it.")
            page.old != null -> NotLoaded(page.old, "this shelf", model::load)
            else -> WhenSlow { Waiting("Loading the shelf") }
        }
    }
}
