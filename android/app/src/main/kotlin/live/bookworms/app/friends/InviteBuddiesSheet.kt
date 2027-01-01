package live.bookworms.app.friends

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Person

/** Asks more [friends] into a buddy read with [room] for so many. */
@Composable
internal fun InviteBuddiesSheet(id: String, title: String, friends: List<Person>, room: Int, buddies: BuddyStore, close: () -> Unit) {
    val saving = rememberSaving("invite to $id")
    // Out here, because what's in a sheet doesn't remember while the phone turns.
    var ticked by rememberSaveable { mutableStateOf(emptyList<String>()) }
    AppSheet("Invite friends", {
        saving.left(buddies.notes::show)
        close()
    }, done = saving.done(false)) {
        val to = friends.filter { it.id in ticked }
        Text(title, style = Theme.display(22))
        FriendTicks(friends, ticked, !saving.busy, room) { ticked = if (it in ticked) ticked - it else ticked + it }
        FormPart(wrong = (saving.answer as? Outcome.Failed)?.words) {
            PillButton("Send invitations", { saving.run { buddies.invite(id, to) } }, Modifier.fillMaxWidth(), enabled = to.size in 1..room, working = saving.busy)
        }
    }
}
