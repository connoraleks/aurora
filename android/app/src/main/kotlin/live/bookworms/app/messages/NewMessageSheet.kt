package live.bookworms.app.messages

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.R
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.ClearButton
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.NoPeople
import live.bookworms.app.friends.PersonRow
import live.bookworms.rules.Friends
import live.bookworms.rules.Person
import live.bookworms.rules.SearchMatch

/** Which friend to [write] to. Without any it leads to where you [find] some. */
@Composable
internal fun NewMessageSheet(friends: FriendStore, write: (Person) -> Unit, find: () -> Unit, close: () -> Unit) {
    val lists by friends.lists.collectAsStateWithLifecycle()
    val trouble by friends.trouble.collectAsStateWithLifecycle()
    LaunchedEffect(friends) { friends.load() }
    // Out here, because what's in a sheet doesn't remember while the phone turns.
    val text = rememberTextFieldState()
    AppSheet("New message", close, way = "Close", full = true) {
        val all = lists?.friends
        when {
            all == null -> NoPeople(trouble) { friends.load(force = true) }
            all.isEmpty() -> EmptyNote("No friends to write to yet", "You can message people once you're friends.") {
                PillButton("Find friends", {
                    close()
                    find()
                })
            }
            else -> {
                FriendField(text)
                val typed = text.text.toString()
                val shown = remember(all, typed) { all.named(typed) }
                if (shown.isEmpty()) Hint("None of your friends match that.") else GlassPanel(Modifier.fillMaxWidth()) {
                    Lines(shown, { it.id }) { person ->
                        PersonRow(person, {
                            close()
                            write(person)
                        })
                    }
                }
            }
        }
    }
}

/** Looks through your friends with what you type in it. */
@Composable
internal fun FriendField(text: TextFieldState) {
    val keys = LocalFocusManager.current
    GlassField(
        text, "Search your friends", keyboard = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search), onSubmit = { keys.clearFocus() },
        start = { TextIcon(R.drawable.tab_search, 20.dp, Theme.card.inkMuted, Modifier.padding(end = 8.dp)) },
        end = { if (text.text.isNotEmpty()) ClearButton { text.clearText() } },
    )
}

/** By name, and only those who match once two letters are [typed]. */
internal fun List<Person>.named(typed: String): List<Person> = (if (typed.trim().length < SearchMatch.MIN_QUERY) this else Friends.match(this, typed)).sortedBy { it.displayName.lowercase() }
