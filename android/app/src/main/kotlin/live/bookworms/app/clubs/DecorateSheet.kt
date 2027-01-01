package live.bookworms.app.clubs

import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.role
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.serialization.Serializable
import live.bookworms.app.data.Club
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Choices
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.Hint
import live.bookworms.app.design.KeepsakeFace
import live.bookworms.app.design.OutlinedChoice
import live.bookworms.app.design.Part
import live.bookworms.app.design.Saving
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.ShelfStyles
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.friends.on
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfLooks
import live.bookworms.app.library.Unasked
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.library.label
import live.bookworms.rules.RoomLook

/** What you've picked for a club, from how it [was] when you began. */
@Serializable
internal data class Picked<T>(val now: T, val was: T)

/** The shelf in a club's room, and the keepsake at each end of it (the "Club room" part of its settings on the iPhone), saved together. What you can set out is what you've earned. */
@Composable
internal fun DecorateSheet(care: ClubCare, looks: ShelfLooks, close: () -> Unit) {
    val known by care.page.page.collectAsStateWithLifecycle()
    val earned by looks.earned.collectAsStateWithLifecycle()
    // Android may have closed the app under this.
    val club = known.club ?: return LaunchedEffect(known.gone) { if (known.gone) close() else care.page.load() }
    val saving = rememberSaving("room of ${club.id}")
    var picked by rememberSaveable(stateSaver = keptAsText<Picked<RoomLook>?>()) { mutableStateOf(null) }
    val look = picked?.run { now.on(club.room, was) } ?: club.room
    val unsaved = look != club.room
    val away = {
        saving.left(care.notes::show)
        close()
    }
    OnlyWhileYours(club, saving, care, ClubCare.ROOM_NOT_YOURS, away)
    fun pick(to: RoomLook) {
        picked = Picked(to, club.room)
        saving.told()
    }
    fun save() = saving.run { care.decorate(look, club.room) }
    // A stamp you just got counts, so your account is asked each time this opens.
    var tries by remember { mutableIntStateOf(1) }
    var asked by remember { mutableIntStateOf(0) }
    var answered by remember { mutableStateOf(true) }
    LaunchedEffect(tries) {
        answered = looks.load()
        asked = tries
    }
    InItsColor(club) {
        AppSheet("Club room", away, unsaved = unsaved, done = saving.done(unsaved), action = SheetAction("Save", saving.busy, unsaved, ::save), save = ::save) {
            val still = !saving.busy
            FormPart("The club's shelf, with the book it finished last and a keepsake at each end.", (saving.answer as? Outcome.Failed)?.words) { RoomSample(club, known.room, look) }
            Part("Shelf") { ShelfStyles(look.shelf, across = 4, still, RoomLook.SHELVES, fewer = 2) { pick(look.copy(shelf = it)) } }
            Part("Keepsakes", "Up to two. Every room has the candle and the plant; the rest are ones you've earned for your own shelves.") {
                val has = earned
                if (!answered) Unasked(if (has == null) "Couldn't load your keepsakes." else "Couldn't check for new keepsakes.", asked == tries) { tries++ }
                // Until your account has answered there's nothing under your finger that could move.
                if (has == null && asked == 0) WhenSlow { Waiting("Loading your keepsakes") } else {
                    Hint("${look.keepsakes.size} of ${RoomLook.MOST} set out")
                    Choices("Keepsakes", RoomLook.choices(has.orEmpty(), club.room.keepsakes + look.keepsakes), if (Theme.largeText) 2 else 3) { keepsake, room ->
                        OutlinedChoice(keepsake.label, keepsake in look.keepsakes, { pick(look.toggled(keepsake)) }, room, still) { KeepsakeFace(keepsake, Modifier.size(44.dp, 66.dp)) }
                    }
                }
            }
        }
    }
}

/** A sheet for who runs the [club] goes once you don't anymore, and [says] so, unless what it's [saving] will. */
@Composable
internal fun OnlyWhileYours(club: Club, saving: Saving, care: ClubCare, says: String, away: () -> Unit) {
    val yours = club.role.isAdmin
    LaunchedEffect(yours) {
        if (yours) return@LaunchedEffect
        if (!saving.busy) care.notes.show(says)
        away()
    }
}
