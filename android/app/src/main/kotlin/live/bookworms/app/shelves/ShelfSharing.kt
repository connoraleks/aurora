package live.bookworms.app.shelves

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import live.bookworms.app.R
import live.bookworms.app.clubs.Ending
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.copyWords
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Days
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.SharedShelves
import live.bookworms.rules.WebLinks
import live.bookworms.rules.WhoSees

/**
 * Who can see your shelf, whether its books are numbered, and the ways to share it (ShelfSharingCard on the
 * iPhone). Friends hear of it only from "Share with friends", and that's once.
 */
@Composable
internal fun ShelfSharing(shelf: SharedShelf, model: ShelfPageModel, library: WhoSees?, friends: FriendStore, doors: PeopleDoors, choose: () -> Unit, number: (Boolean) -> Unit) = TitledCard("Sharing") {
    val saving = rememberSaving("sharing ${shelf.id}")
    val who = SharedShelves.said(shelf.audience, library)
    Ending({ SmallPill(who, choose, after = R.drawable.unfold, says = "Who can see it: $who. Choose another") }) { modifier ->
        Column(modifier, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text("Who can see it", style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            Text(SharedShelves.line(shelf.audience), color = Theme.colors.inkMuted, style = Theme.footnote)
        }
    }
    SwitchRow("Number the books", "1, 2, 3 in the order you put them.", shelf.numbered, number)
    if (SharedShelves.closed(shelf.audience, library)) Hint(SharedShelves.closedNote(shelf.audience))
    else Ways(shelf, saving.busy, { close -> SendShelfSheet(model, friends, doors, close) }) { saving.run { model.share() } }
    (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
}

@Composable
private fun Ways(shelf: SharedShelf, sharing: Boolean, send: @Composable (close: () -> Unit) -> Unit, share: () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
    val context = LocalContext.current
    var asks by rememberSaveable { mutableStateOf(false) }
    var copied by rememberSaveable { mutableStateOf(false) }
    var sends by rememberSaveable { mutableStateOf(false) }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        SmallPill(if (sharing) "Sharing…" else if (shelf.sharedAt != null) "Shared with friends" else "Share with friends", { asks = true }, enabled = !sharing && shelf.sharedAt == null, strong = true)
        SmallPill("Send to one friend", { sends = true })
        SmallPill(if (copied) "Link copied" else "Copy link", {
            context.copyWords(WebLinks.shelf(shelf.id))
            copied = true
        }, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, icon = R.drawable.link)
    }
    shelf.sharedAt?.let { at -> SharedShelves.status(shelf, Days.shortDay(Days.dayKey(at, ZoneId.systemDefault().id))) }?.let { Text(it, color = Theme.colors.inkMuted, style = Theme.footnote) }
    if (sends) send { sends = false }
    if (asks) Question("Share this shelf with friends?", "Share", share, message = "It shows once in their Activity, with your notes. Books you keep private stay out of it.", danger = false) { asks = false }
}
