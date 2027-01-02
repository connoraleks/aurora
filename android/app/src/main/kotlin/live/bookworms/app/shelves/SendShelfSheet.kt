package live.bookworms.app.shelves

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import java.util.UUID
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Saving
import live.bookworms.app.design.SmallPill
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.NoPeople
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.friends.PersonRow
import live.bookworms.app.library.Outcome
import live.bookworms.app.messages.FriendField
import live.bookworms.app.messages.named
import live.bookworms.rules.Person

/** A shelf on its way to friends, one at a time. */
internal class SendingShelf(private val model: ShelfPageModel) : Saving() {
    /** Whom it's going to. */
    var to by mutableStateOf<String?>(null)
        private set

    /** Who got it since the sheet was opened, each with your chat. */
    var sent by mutableStateOf(emptyMap<String, String>())
        private set

    /** What each friend's message is called until it's there: with the same id for every try it can't arrive twice. */
    private val ids = HashMap<String, String>()

    fun send(friend: Person) {
        if (busy) return
        to = friend.id
        run {
            model.sendTo(friend, ids.getOrPut(friend.id) { "${UUID.randomUUID()}" }) { chat ->
                ids -= friend.id
                sent = sent + (friend.id to chat)
            }
        }
    }

    /** The sheet is gone. The next one starts over. */
    fun over() {
        left(model.notes::show)
        sent = emptyMap()
    }
}

/** Which friend gets your shelf's link, as a message from you (SendShelfSheet on the iPhone). */
@Composable
internal fun SendShelfSheet(model: ShelfPageModel, friends: FriendStore, doors: PeopleDoors, close: () -> Unit) {
    val lists by friends.lists.collectAsStateWithLifecycle()
    val trouble by friends.trouble.collectAsStateWithLifecycle()
    LaunchedEffect(friends) { friends.load() }
    val sending = viewModel(key = "send shelf ${model.id}") { SendingShelf(model) }.also { LaunchedEffect(it) { it.shown() } }
    val text = rememberTextFieldState()
    val leave = {
        sending.over()
        close()
    }
    AppSheet("Send to a friend", leave, way = "Close", full = true) {
        val all = lists?.friends
        when {
            all == null -> NoPeople(trouble) { friends.load(force = true) }
            all.isEmpty() -> EmptyNote("You have no friends here yet", "Find people in Friends, then send them this shelf.") {
                PillButton("Find friends", {
                    leave()
                    doors.people(true)
                })
            }
            else -> {
                FriendField(text)
                val typed = text.text.toString()
                val shown = remember(all, typed) { all.named(typed) }
                if (shown.isEmpty()) Hint("None of your friends match that.") else GlassPanel(Modifier.fillMaxWidth()) {
                    Lines(shown, { it.id }) { friend ->
                        PersonRow(friend, null) {
                            val chat = sending.sent[friend.id]
                            if (chat == null) SmallPill(if (sending.busy && sending.to == friend.id) "Sending…" else "Send", { sending.send(friend) }, says = "Send to ${friend.displayName}", enabled = !sending.busy)
                            else CardAction("Sent. Open chat", Modifier.semantics { liveRegion = LiveRegionMode.Polite }) {
                                leave()
                                doors.messages.chat(chat)
                            }
                        }
                    }
                }
            }
        }
        (sending.answer as? Outcome.Failed)?.let { Problem(it.words) { sending.told() } }
    }
}
