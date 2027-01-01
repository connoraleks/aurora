package live.bookworms.app.clubs

import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubsBackend
import live.bookworms.app.data.InvitePreview
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.unlessOffline
import live.bookworms.app.usage.CountSheet
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubWords
import live.bookworms.rules.InviteCodes
import live.bookworms.rules.Screen

/** What a code opens. */
internal sealed interface Invite {
    data object Looking : Invite

    /** [yours]: you're in that club already. */
    data class Good(val code: String, val club: InvitePreview, val yours: Boolean) : Invite
    data object Bad : Invite

    /** It couldn't be asked. [words] are for the reader. */
    data class Unknown(val words: String) : Invite
}

/** Looks up the code in the sheet, while the phone turns too. */
internal class InviteModel(private val backend: ClubsBackend, private val store: ClubStore) : ViewModel() {
    /** Null while there's no whole code. */
    var invite by mutableStateOf<Invite?>(null)
        private set
    private var code = ""
    private var looking: Job? = null

    /** What's in the field now. A newer one takes an older one's place, also while that's asked about. False when it's the same. */
    fun typed(text: String): Boolean {
        val now = InviteCodes.extract(text)
        if (now == code) return false
        code = now
        look()
        return true
    }

    fun look() {
        looking?.cancel()
        if (code.length < InviteCodes.LENGTH) {
            invite = null
            return
        }
        if (!InviteCodes.isWhole(code)) {
            invite = Invite.Bad
            return
        }
        val asked = code
        invite = Invite.Looking
        looking = viewModelScope.launch {
            invite = try {
                val club = backend.previewInvite(asked)
                if (club != null) store.load()
                if (club == null) Invite.Bad else Invite.Good(asked, club, yours = store.lists.value?.clubs.orEmpty().any { it.id == club.clubId })
            } catch (e: BackendError) {
                Invite.Unknown("Couldn't look up that invite. Try again.".unlessOffline(e))
            }
        }
    }

    /** The sheet is gone. */
    fun left() {
        code = ""
        look()
    }
}

/**
 * Paste an invite's link or type its code, see the club, and join it (JoinClubSheet on the iPhone).
 * It starts with the code [from] a link, and one that comes meanwhile takes its place. The club [open]s then, [toVote][live.bookworms.rules.ClubShowing.toVote] when that's what the link was for. A [book] it shows opens over the invite with this code.
 */
@Composable
internal fun JoinClubSheet(backend: ClubsBackend, store: ClubStore, notes: Notes, from: String, open: (clubId: String, toVote: Boolean) -> Unit, book: (code: String, bookId: String) -> Unit, close: () -> Unit) {
    CountSheet(Screen.JoinAClub)
    val model = viewModel(key = "invite") { InviteModel(backend, store) }
    val saving = rememberGettingIn("join a club")
    val context = LocalContext.current
    val field = rememberTextFieldState()
    /** The link's code that stands in the field, or did before you changed it. */
    var led by rememberSaveable { mutableStateOf("") }
    var nothingToPaste by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(from) {
        if (from == led) return@LaunchedEffect
        led = from
        field.setTextAndPlaceCursorAtEnd(InviteCodes.format(from))
    }
    val gone = { into: String? ->
        val toVote = (model.invite as? Invite.Good)?.club?.showing?.toVote == true
        model.left()
        saving.left(notes, close) { open(it, toVote) }
        into?.let { open(it, toVote) }
    }
    // Your own needs no joining.
    var opens by rememberSaveable { mutableStateOf<String?>(null) }
    AppSheet("Join a club", { gone(opens) }, done = opens != null || saving.done(unsaved = false)) {
        FormPart(wrong = if (nothingToPaste) "There's no text to paste." else null) {
            Text("Paste the invite link, or type the code.", color = Theme.colors.inkMuted)
            val large = Theme.largeText
            val paste = @Composable {
                SmallPill("Paste", {
                    val words = context.pasted()
                    nothingToPaste = words == null
                    if (words != null) field.setTextAndPlaceCursorAtEnd(words)
                }, icon = R.drawable.paste, says = "Paste invite")
            }
            GlassField(
                field, "XXXXX-XXXXX", name = "Invite link or code", style = Theme.body.copy(fontSize = 20.sp, lineHeight = 24.sp, fontFamily = FontFamily.Monospace),
                keyboard = KeyboardOptions(KeyboardCapitalization.Characters, autoCorrectEnabled = false, imeAction = ImeAction.Done),
                onChange = {
                    if (field.text.isNotEmpty()) nothingToPaste = false
                    if (model.typed(field.text.toString())) saving.told()
                },
                end = paste.takeUnless { large },
            )
            // Beside it a whole code wouldn't fit.
            if (large) paste()
        }
        when (val invite = model.invite) {
            null -> {}
            Invite.Looking -> Waiting("Looking up the invite")
            Invite.Bad -> FormPart(wrong = "This invite doesn't work. It may have expired, been revoked or used up. Ask whoever sent it for a new link.") {}
            is Invite.Unknown -> FormPart(wrong = invite.words) { PillButton("Try again", model::look, Modifier.fillMaxWidth(), kind = PillKind.Secondary) }
            is Invite.Good -> {
                val showing = invite.club.showing
                Opens(invite)
                // A book opened now would take the sheet away before it can lead you into the club.
                if (showing != null) ShownBooks(invite.club.name, showing, enabled = !saving.busy) { book(invite.code, it) }
                FormPart(wrong = (saving.answer as? Outcome.Failed)?.words) {
                    if (invite.yours) {
                        PillButton(showing?.open ?: "Open club", { opens = invite.club.clubId }, Modifier.fillMaxWidth())
                    } else {
                        PillButton(showing?.join ?: "Join club", { saving.into { store.join(invite.code, invite.club.clubId) } }, Modifier.fillMaxWidth(), working = saving.busy)
                    }
                }
            }
        }
    }
}

/** The club behind a code. */
@Composable
private fun Opens(invite: Invite.Good) = GlassPanel(Modifier.fillMaxWidth().semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }) {
    val club = invite.club
    Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
        ClubEmblem(club.look, 56.dp, says = club.look.emblemLabel(club.name))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Hint(if (invite.yours) "You're already in" else "You're invited to join")
            Text(club.name, style = Theme.display(26))
            if (invite.yours) return@Column
            ClubMotto(club.look)
            Hint(ClubWords.members(club.members) + if (club.role == ClubRole.Admin) " · you'll join as an admin" else "")
        }
    }
}

/** The text on the clipboard, if there's any. */
private fun Context.pasted(): String? = getSystemService(ClipboardManager::class.java).primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(this)?.toString()?.trim()?.ifEmpty { null }
