package live.bookworms.app.home

import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.R
import live.bookworms.app.clubs.ClubStore
import live.bookworms.app.data.AccountBackend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Invitation
import live.bookworms.app.data.Me
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.twice
import live.bookworms.app.library.unlessOffline
import live.bookworms.app.search.clubs

/** What Home has for a new reader, one card at a time. */
internal sealed interface FirstDay {
    /** Not known yet. */
    data object Wait : FirstDay

    /** Set a goal for this [year], in December and January. It can start [later]. */
    data class Goal(val year: Int, val later: Boolean) : FirstDay

    /** What's left to do, and what you did. */
    data class Steps(val hasBook: Boolean, val hasClub: Boolean, val hasFriend: Boolean) : FirstDay

    /** Bring somebody: you logged your first reading and have no friend here, or no club. Without one you can [start] it. */
    data class Invite(val start: Boolean) : FirstDay

    data object Nothing : FirstDay

    companion object {
        /** [hasClub], [hasFriend], [hidden] and [invitation] are null until they're known. Without a page of yours there's [nowhere] to bring somebody. */
        fun of(hasBook: Boolean, hasClub: Boolean?, hasFriend: Boolean?, hidden: Boolean?, invitation: Invitation?, nowhere: Boolean): FirstDay = when {
            hasClub == null || hasFriend == null || hidden == null -> Wait
            hasClub && hasFriend -> if (hasBook || hidden) Nothing else Steps(hasBook = false, hasClub = true, hasFriend = true)
            invitation == null -> if (hidden) Nothing else Wait
            invitation.hasLogged && !invitation.done && !nowhere -> Invite(start = !hasClub)
            hidden -> Nothing
            else -> Steps(hasBook, hasClub, hasFriend)
        }
    }
}

/**
 * What a new reader did and put away. Whether you hid "Getting started" is kept on the phone for
 * each person, and whether to ask you to bring somebody is on the account.
 */
class GettingStarted(private val backend: AccountBackend, private val friends: FriendStore, private val clubs: ClubStore, private val copies: SavedCopies, private val userId: String, private val notes: Notes) : ViewModel() {
    private val state = MutableStateFlow<Boolean?>(null)
    /** Null until it's known. */
    val hidden: StateFlow<Boolean?> = state.asStateFlow()

    private val asked = MutableStateFlow<Invitation?>(null)
    /** Null until it was asked. When it couldn't be, you aren't invited to anything. */
    val invitation: StateFlow<Invitation?> = asked.asStateFlow()

    /** You closed it, whatever an answer from before that says. */
    private var closed = false

    init {
        viewModelScope.launch {
            val kept = known()
            state.compareAndSet(null, kept)
        }
    }

    suspend fun known(): Boolean = copies.read(userId, COPY, Boolean.serializer()) == true

    fun hide() {
        state.value = true
        viewModelScope.launch { copies.write(userId, COPY, Boolean.serializer(), true) }
    }

    /** Whether somebody is your friend, or you asked them. Null until that's known. */
    @Composable
    internal fun hasFriend(): Boolean? {
        val lists by friends.lists.collectAsStateWithLifecycle()
        return lists?.run { this.friends.isNotEmpty() || outgoing.isNotEmpty() }
    }

    /** Whether you're in a club. Null until that's known. */
    @Composable
    internal fun hasClub(): Boolean? = clubs.lists.collectAsStateWithLifecycle().value?.clubs?.isNotEmpty()

    /** Nobody can say who your friends are. */
    @Composable
    internal fun friendsLost(): Boolean = friends.trouble.collectAsStateWithLifecycle().value != null

    /** Or which clubs you're in. */
    @Composable
    internal fun clubsLost(): Boolean = clubs.trouble.collectAsStateWithLifecycle().value != null

    /** Asks what's needed to know which card to show, and nothing once there's none left. */
    suspend fun load() {
        val lists = friends.lists.value
        if (lists != null && (lists.friends.isNotEmpty() || lists.outgoing.isNotEmpty()) && clubs.lists.value?.clubs?.isNotEmpty() == true) return
        if (state.value == true && asked.value?.done == true) return
        viewModelScope.launch {
            launch { friends.load() }
            launch { clubs.load() }
            val answer = try {
                backend.invitation()
            } catch (_: BackendError) {
                asked.value ?: Invitation(hasLogged = false, done = false)
            }
            asked.value = answer.copy(done = answer.done || closed)
        }.join()
    }

    /** Puts the invitation away. It's back when that didn't save. */
    suspend fun close(): Outcome {
        closed = true
        asked.update { it?.copy(done = true) }
        return viewModelScope.outlasting(notes) {
            try {
                twice { backend.closeInvitation() }
                Outcome.Saved
            } catch (e: BackendError) {
                closed = false
                asked.update { it?.copy(done = false) }
                Outcome.Failed(BookActions.DIDNT_SAVE.unlessOffline(e))
            }
        }
    }

    private companion object {
        const val COPY = "getting-started-hidden"
    }
}

/** Which card Home has now for a new reader, with [hasBook] or without. */
@Composable
internal fun GettingStarted.today(hasBook: Boolean, me: Me?): FirstDay {
    val hidden by hidden.collectAsStateWithLifecycle()
    val invitation by invitation.collectAsStateWithLifecycle()
    val hasFriend = hasFriend()
    val hasClub = hasClub()
    if (hasFriend == null && friendsLost() || hasClub == null && clubsLost()) return FirstDay.Nothing
    return FirstDay.of(hasBook, hasClub, hasFriend, hidden, invitation, nowhere = me?.username == null)
}

/** The top of a card you can put away. */
@Composable
internal fun Closable(title: String, says: String, close: () -> Unit) = Row(verticalAlignment = Alignment.CenterVertically) {
    Text(title, Modifier.weight(1f).padding(vertical = 6.dp).semantics { heading() }, style = Theme.display(22))
    // Its mark lines up with the card's edge.
    IconButton(close, Modifier.offset(x = 14.dp).size(48.dp).semantics { contentDescription = says }) { TextIcon(R.drawable.close, 20.dp, Theme.colors.inkMuted) }
}

/** "Getting started" (GettingStartedCard on the iPhone): add your first book, or bring your library, get into a club and find a friend. */
@Composable
internal fun GettingStartedCard(did: FirstDay.Steps, add: () -> Unit, import: () -> Unit, clubs: () -> Unit, findFriends: () -> Unit, hide: () -> Unit, modifier: Modifier = Modifier) = GlassPanel(modifier.fillMaxWidth()) {
    Column {
        Closable("Getting started", "Hide getting started", hide)
        Step("Add a book you're reading", "Any format: paper, e-reader or audiobook.", did.hasBook, "Add", add, Modifier.padding(top = 6.dp))
        if (!did.hasBook) {
            Row(
                Modifier.padding(top = 8.dp).clickable(role = Role.Button, onClick = import).defaultMinSize(minHeight = 48.dp).padding(vertical = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
            ) {
                TextIcon(R.drawable.download, 22.dp, Theme.colors.accent)
                Text("Or bring your library from Goodreads, StoryGraph, Hardcover or Audible", color = Theme.colors.accent, style = Theme.footnote.copy(fontWeight = FontWeight.Medium))
            }
        }
        Step("Join or start a club", "Got an invite code? Use Join with a code.", did.hasClub, "Clubs", clubs, Modifier.padding(top = 14.dp))
        Step("Add a friend", "Friends see what you're reading and can cheer you on.", did.hasFriend, "Find", findFriends, Modifier.padding(top = 14.dp))
    }
}

@Composable
private fun Step(title: String, detail: String, done: Boolean, action: String, act: () -> Unit, modifier: Modifier) {
    val large = Theme.largeText
    val go = @Composable { SmallPill(action, act, says = title) }
    val mark = 22.dp * LocalDensity.current.fontScale.coerceIn(1f, 2f)
    val words = Theme.body.copy(fontWeight = FontWeight.Medium)
    if (done) return Row(modifier.clearAndSetSemantics { contentDescription = "$title, done" }, horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = if (large) Alignment.Top else Alignment.CenterVertically) {
        Icon(painterResource(R.drawable.check_circle), null, Modifier.size(mark), tint = Theme.colors.accent)
        Text(title, color = Theme.colors.inkMuted, style = words.copy(textDecoration = TextDecoration.LineThrough))
    }
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = if (large) Alignment.Top else Alignment.CenterVertically) {
        Box(Modifier.size(mark).padding(1.dp).border(1.5.dp, Theme.colors.inkMuted, CircleShape))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = words)
            Text(detail, color = Theme.colors.inkMuted, style = Theme.footnote)
            if (large) Box(Modifier.padding(top = 10.dp)) { go() }
        }
        if (!large) go()
    }
}

/** "Reading's better together" (InvitePromptCard on the iPhone), after your first log. [start]s a club when you're in none, or [club] brings people into one you run. */
@Composable
internal fun BringSomebody(invite: () -> Unit, start: (() -> Unit)?, club: (() -> Unit)?, close: () -> Unit, modifier: Modifier = Modifier) = GlassPanel(modifier.fillMaxWidth()) {
    Column {
        Closable("Reading's better together", "Hide invite card", close)
        Text("Bring a friend or your whole club along. They can log however they read: paper, e-reader or audiobook.", color = Theme.colors.inkMuted, style = Theme.callout)
        FlowRow(Modifier.padding(top = 12.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            SmallPill("Invite a friend", invite, icon = R.drawable.share, strong = true)
            if (start != null) SmallPill("Start a club", start) else if (club != null) SmallPill("Invite your club", club)
        }
    }
}
