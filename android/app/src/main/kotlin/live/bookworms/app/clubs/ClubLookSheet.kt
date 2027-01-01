package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.Club
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.ColorRow
import live.bookworms.app.design.ColorSheet
import live.bookworms.app.design.Dab
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Inks
import live.bookworms.app.design.OnTheme
import live.bookworms.app.design.OutlinedChoice
import live.bookworms.app.design.Part
import live.bookworms.app.design.PlateEditor
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.Theme
import live.bookworms.app.design.color
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.friends.on
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ClubLook
import live.bookworms.rules.Meetings

/** A club's color, its emblem and its motto (the "Club color", "Club emblem" and "Club motto" parts of its settings on the iPhone), saved together. */
@Composable
internal fun ClubLookSheet(care: ClubCare, club: Club, close: () -> Unit) {
    val saving = rememberSaving("look of ${club.id}")
    var picked by rememberSaveable(stateSaver = keptAsText<Picked<ClubLook>?>()) { mutableStateOf(null) }
    var coloring by rememberSaveable { mutableStateOf(false) }
    val look = picked?.run { now.on(club.look, was) } ?: club.look
    // Out here, because what's in a sheet doesn't remember while the phone turns.
    val motto = rememberTextFieldState(club.look.motto)
    // Somebody else's comes in where you left it.
    LaunchedEffect(club.look.motto) { if ("${motto.text}" != look.motto) motto.setTextAndPlaceCursorAtEnd(look.motto) }
    val unsaved = look.clean != club.look
    val long = Meetings.tooLong(ClubLook.oneLine(look.motto), ClubLook.MOST_MOTTO)
    val fits = long == null && look.emblem?.problem == null
    val away = {
        saving.left(care.notes::show)
        close()
    }
    OnlyWhileYours(club, saving, care, ClubCare.LOOK_NOT_YOURS, away)
    val still = !saving.busy
    fun pick(change: (ClubLook) -> ClubLook) {
        if (!still) return
        picked = Picked(change(look), club.look)
        saving.told()
    }
    fun save() = saving.run { care.dress(look.clean, club.look) }
    val sample = @Composable { LookSample(look, club.name) }
    AppSheet("Club look", away, unsaved = unsaved, done = saving.done(unsaved), action = SheetAction("Save", saving.busy, unsaved && fits, ::save), save = ::save.takeIf { fits }) {
        FormPart(wrong = (saving.answer as? Outcome.Failed)?.words) { sample() }
        Part("Club color", "The club's page and its club card are in this color. The emblem and motto keep their own ink.") {
            val ink = look.emblem?.ink
            val match = if (ink == null) "No color" else "Match the emblem"
            OutlinedChoice(match, look.color == null, { pick { it.copy(color = null) } }, Modifier.fillMaxWidth(), still, named = false) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (ink != null) Dab(ink)
                    Text(match, color = Theme.colors.ink, style = Theme.callout)
                }
            }
            Inks("Club color", { it.color == look.color }, still) { one -> pick { it.copy(color = one.color) } }
            ColorRow("Any color", look.shownColor ?: Bookplate.sample(club.name).ink.color, still) { coloring = true }
        }
        Part("Club emblem") {
            PlateEditor(
                look.emblem, club.name, "Members see it on the club's page and its card. It also shows on invites and on the club's share pictures.", "Make an emblem", "Remove emblem", null, still,
            ) { change -> pick { it.copy(emblem = change(it.emblem)) } }
        }
        Part("Club motto") {
            FormPart("Optional. One short line, up to ${ClubLook.MOST_MOTTO} characters. It prints in the emblem's ink.", long) {
                GlassField(
                    motto, "One more chapter", name = "Motto", enabled = still, wrong = long != null, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Done),
                    onChange = { "${motto.text}".let { typed -> if (typed != look.motto) pick { it.copy(motto = typed) } } },
                )
            }
        }
    }
    if (coloring) ColorSheet("Club color", look.shownColor ?: Bookplate.sample(club.name).ink.color, { hex -> pick { it.copy(color = hex) } }, { coloring = false }, sample)
}

/** How it looks on the club's page: its emblem, its name and its motto, on its color. */
@Composable
private fun LookSample(look: ClubLook, name: String) = Box(Modifier.semantics(mergeDescendants = true) { contentDescription = "How it looks on the club's page" }) {
    OnTheme(look.theme) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            ClubEmblem(look, 48.dp)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(name, color = Theme.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.display(20))
                ClubMotto(look.clean)
            }
        }
    }
}
