package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import live.bookworms.app.book.ReportSheet
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubMember
import live.bookworms.app.data.ClubSwitch
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.PageDress
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.dressOf
import live.bookworms.app.design.leaving
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.friends.PersonRow
import live.bookworms.app.library.MoreButton
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.settings.SettingSwitch
import live.bookworms.app.settings.SettingsCard
import live.bookworms.app.settings.Under
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.ClubRole
import live.bookworms.rules.Person
import live.bookworms.rules.Superlative
import live.bookworms.rules.Superlatives
import live.bookworms.rules.Words

/** What the page asks before it's done. */
private enum class Asks { TakeOut, HandOver, Leave }

/**
 * A club's settings (ClubSettingsView on the iPhone): what it's called, how it looks, its chat, its superlatives
 * and who runs it for those who do, and for everybody the way to report it and out of it. It's in the club's own
 * color. [atSwitches] starts at the superlatives.
 */
@Composable
fun ClubSettingsPage(care: ClubCare, me: String, doors: ClubDoors, atSwitches: Boolean = false, back: () -> Unit) {
    val known by care.page.page.collectAsStateWithLifecycle()
    val changing by care.changing.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(care, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { care.load() } }
    val scope = rememberCoroutineScope()
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val does: (suspend () -> Outcome) -> Unit = { change -> scope.launch { (change() as? Outcome.Failed)?.let { problem = it.words } } }
    var asks by rememberSaveable { mutableStateOf<Asks?>(null) }
    var whom by rememberSaveable { mutableStateOf<String?>(null) }
    var deletes by rememberSaveable { mutableStateOf(false) }
    var dresses by rememberSaveable { mutableStateOf(false) }
    val club = known.club
    val form = rememberDescribed(club)
    val waits = club != null && club.role.isAdmin && form.changed(club)
    var saved by rememberSaveable { mutableStateOf(false) }
    val saving = rememberSaving("club settings")
    LaunchedEffect(saving.answer) {
        if (saving.answer == Outcome.Saved) {
            saved = true
            saving.told()
        }
    }
    LaunchedEffect(waits) { if (waits) saved = false }
    // What was wrong isn't, once it's typed differently.
    val typed = form.name.text.toString() to form.about.text.toString()
    var tried by rememberSaveable { mutableStateOf<Pair<String, String>?>(null) }
    val describe: suspend () -> Outcome = {
        tried = form.name.text.toString() to form.about.text.toString()
        care.describe(form.name.text.toString(), form.about.text.toString())
    }
    val leave = leaving(waits, {
        val answer = describe()
        if (answer is Outcome.Failed) saving.run { answer }
        answer
    }, { club?.let(form::discard) }, back)
    PageDress(club?.look?.theme?.let { dressOf(Theme.look, it) }, null) {
        SubPage(leave, "Club settings", width = 720.dp, again = { care.load() }) {
            if (club == null) return@SubPage NoClub(known) { scope.launch { care.load() } }
            known.old?.let { OutOfDate(it, what = "club", whose = "this") }
            if (club.role.isAdmin) {
                val wrong = (saving.answer as? Outcome.Failed)?.words?.takeIf { typed == tried }
                NameCard(form, wrong, waits, saving.busy, saved) { saving.run(describe) }
                LooksCard(club, { doors.decorate(club.id) }) { dresses = true }
                Switches(care, club.members.size, atSwitches, does)
            }
            MembersCard(club, me, changing, { member, role -> does { care.setRole(member, role) } }) {
                whom = it.userId
                asks = Asks.TakeOut
            }
            if (club.role == ClubRole.Owner) HandOverCard(club, me) {
                whom = it.userId
                asks = Asks.HandOver
            }
            if (club.role.isAdmin) ReportsCard(known.reports) { doors.reports(club.id) } else ReportCard(care)
            OutCard(club, enabled = me !in changing) { if (club.role.canLeave) asks = Asks.Leave else deletes = true }
        }
        if (club != null && dresses) ClubLookSheet(care, club) { dresses = false }
    }
    if (club != null) {
        val member = club.members.find { it.userId == whom }
        val done = { asks = null }
        when (asks) {
            Asks.TakeOut -> member?.let { Question("Remove ${it.name} from the club?", "Remove", { does { care.takeOut(it) } }, "They'll need a new invite to come back.", close = done) }
            Asks.HandOver -> member?.let { Question("Make ${it.name} the owner?", "Make owner", { does { care.handOver(it) } }, "You'll be an admin.", danger = false, close = done) }
            Asks.Leave -> Question("Leave ${club.name}?", "Leave the club", { does(care::leave) }, "You'll need a new invite to come back.", close = done)
            null -> {}
        }
        // Its card went with what you may do.
        if (!club.role.isAdmin) (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
        if (deletes) DeleteClubSheet(club, care) { deletes = false }
    }
    problem?.let { Problem(it) { problem = null } }
}

/** What a club is called and about, as you type it. */
private class Described(val name: TextFieldState, val about: TextFieldState) {
    fun changed(from: Club) = name.text.trim().toString() != from.name.trim() || about.text.trim().toString() != from.description.orEmpty().trim()

    fun discard(to: Club) {
        name.setTextAndPlaceCursorAtEnd(to.name)
        about.setTextAndPlaceCursorAtEnd(to.description.orEmpty())
    }
}

/** It stays while the phone turns. What somebody else changed since comes in where you left it as it was. */
@Composable
private fun rememberDescribed(club: Club?): Described {
    val form = Described(rememberTextFieldState(), rememberTextFieldState())
    var had by rememberSaveable { mutableStateOf("" to "") }
    if (club != null) LaunchedEffect(club.name, club.description) {
        val now = club.name to club.description.orEmpty()
        if (form.name.text.toString() == had.first) form.name.setTextAndPlaceCursorAtEnd(now.first)
        if (form.about.text.toString() == had.second) form.about.setTextAndPlaceCursorAtEnd(now.second)
        had = now
    }
    return form
}

@Composable
private fun NameCard(form: Described, wrong: String?, waits: Boolean, busy: Boolean, saved: Boolean, save: () -> Unit) = TitledCard("Name and description") {
    FormPart(wrong = wrong) {
        GlassField(form.name, "Club name", keyboard = KeyboardOptions(KeyboardCapitalization.Words, imeAction = ImeAction.Next))
        GlassField(form.about, "Description (optional)", lines = 6, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
        PillButton("Save", save, Modifier.fillMaxWidth(), enabled = waits, working = busy)
        if (saved) Hint("Saved.", Modifier.semantics { liveRegion = LiveRegionMode.Polite })
    }
}

/** The two sheets its look is made in, with what there is now. */
@Composable
private fun LooksCard(club: Club, decorate: () -> Unit, dress: () -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    Column {
        val out = club.room.keepsakes.size
        ActionRow(null, "Club room", "${club.room.shelf.label}, ${if (out == 0) "no keepsakes" else Words.counted(out, "keepsake")}", onClick = decorate)
        RowDivider(Modifier.padding(vertical = 4.dp))
        ActionRow(null, "Club look", onClick = dress)
        Under("Look is the club's color, its emblem and its motto.")
    }
}

/** Brings this into view once, clear of the tabs, when the page opens [here]. */
@Composable
private fun Modifier.startingHere(here: Boolean): Modifier {
    if (!here) return this
    val bringer = remember { BringIntoViewRequester() }
    val tabs = with(LocalDensity.current) { LocalPageRoom.current.calculateBottomPadding().toPx() }
    var size by remember { mutableStateOf<IntSize?>(null) }
    var brought by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        val all = snapshotFlow { size }.filterNotNull().first()
        if (!brought) bringer.bringIntoView(Rect(0f, 0f, all.width.toFloat(), all.height + tabs))
        brought = true
    }
    return bringIntoViewRequester(bringer).onSizeChanged { size = it }
}

private const val CHAT = "One chat for everyone in the club. A message about a book stays covered until each member gets there. Switched off, nobody can read or write in it, and what was said comes back when you switch it on."

/** What sharing it means, and who may. */
private const val SHARING = "The owner and admins can share what the club is voting on, or what's up next, with a picture and a link. Anyone with the link can join. Switched on, every member can share it too. Switched off, links that members shared stop working."

private fun superlatives(members: Int) = "A few friendly titles for the club's last ${Superlatives.DAYS} days, on the club's page for members: ${Superlative.entries.joinToString { it.title }}. Only firsts are named, two members can share a title, and there is never one for reading or talking least. Reading titles only count members who share their reading with the club." +
    if (members < Superlatives.MEMBERS_NEEDED) " ${Superlatives.SMALL}" else ""

/** Its chat, and its superlatives. They're asked about together, so they fail together too. */
@Composable
private fun Switches(care: ClubCare, members: Int, atSwitches: Boolean, does: (suspend () -> Outcome) -> Unit) {
    val switched by care.switched.collectAsStateWithLifecycle()
    val trouble by care.trouble.collectAsStateWithLifecycle()
    val failed = trouble
    if (switched.isEmpty() && failed != null) return TitledCard("Chat, sharing and superlatives") { NotLoaded(failed, "the club's switches") { care.load() } }
    val switch = @Composable { which: ClubSwitch, title: String, label: String, note: String -> SettingsCard(title, { SettingSwitch(label, note, switched[which], null) { does { care.switch(which, it) } } }) }
    switch(ClubSwitch.Chat, "Chat", "Club chat", CHAT)
    switch(ClubSwitch.Sharing, "Sharing", "Let every member share", SHARING)
    Box(Modifier.startingHere(atSwitches)) { switch(ClubSwitch.Superlatives, "Superlatives", "Hand out superlatives", superlatives(members)) }
}

@Composable
private fun MembersCard(club: Club, me: String, changing: Set<String>, make: (ClubMember, ClubRole) -> Unit, takeOut: (ClubMember) -> Unit) = TitledCard("Members · ${Words.formatCount(club.members.size)}") {
    Column {
        Lines(club.members, { it.userId }) { member ->
            val you = member.userId == me
            val choices = if (you) emptyList() else listOfNotNull(
                (if (member.role == ClubRole.Admin) ClubRole.Member else ClubRole.Admin).takeIf { club.role.canChangeRole(member.role) }?.let { Choice(if (it == ClubRole.Admin) "Make admin" else "Make member") { make(member, it) } },
                if (club.role.canRemove(member.role)) Choice("Remove from club", danger = true) { takeOut(member) } else null,
            )
            val person = member.person
            PersonRow(
                (person ?: Person(member.userId, "", member.name)).let { if (you) it.copy(displayName = "${it.displayName} (you)") else it }, null, member.about(),
                if (member.role.label == null && choices.isEmpty()) null else ({
                    RoleTag(member.role)
                    if (member.userId in changing && !you) Box(Modifier.size(48.dp).semantics { contentDescription = "Saving ${member.name}" }, contentAlignment = Alignment.Center) {
                        CircularProgressIndicator(Modifier.size(20.dp), color = Theme.colors.accent, strokeWidth = 2.5.dp)
                    } else if (choices.isNotEmpty()) MoreButton("Manage ${member.name}") { choices }
                }),
            )
        }
        Under("Admins invite people, schedule meetings, choose books and look after discussion. ${if (club.role == ClubRole.Owner) "Only you can make admins." else "The owner makes admins."}")
    }
}

@Composable
private fun HandOverCard(club: Club, me: String, pick: (ClubMember) -> Unit) {
    val others = club.members.filter { it.userId != me && it.person != null }
    var open by rememberSaveable { mutableStateOf(false) }
    if (others.isNotEmpty()) SettingsCard("Hand over the club", {
        Box {
            ActionRow(null, "Make someone else the owner") { open = true }
            ChoiceMenu(open, { open = false }, others.map { Choice(it.name, note = "@${it.person?.username}") { pick(it) } })
        }
    }, note = "The new owner can do everything you can. You stay on as an admin.")
}

@Composable
private fun ReportsCard(open: Int, show: () -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    Column {
        ActionRow(null, "Reports", if (open > 0) "${Words.formatCount(open)} open" else null, onClick = show)
        Under("What members reported in this club's chat, discussions and meetings.")
    }
}

@Composable
private fun ReportCard(care: ClubCare) {
    var reports by rememberSaveable { mutableStateOf(false) }
    GlassPanel(Modifier.fillMaxWidth()) { ActionRow(null, "Report club") { reports = true } }
    if (reports) ReportSheet("Report club", care::report) { reports = false }
}

/** The way out, or for the owner the end of it. */
@Composable
private fun OutCard(club: Club, enabled: Boolean, ask: () -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    Column {
        ActionRow(null, "${if (club.role.canLeave) "Leave" else "Delete"} ${club.name}…", lead = false, enabled = enabled, color = Theme.colors.danger, onClick = ask)
        Under(if (club.role.canLeave) "You can join again with a new invite. Your comments stay in the discussion." else "As the owner you can't leave; hand the club to someone else first. Or delete it for everyone.")
    }
}

/** What goes, what stays, and the club's name to type before it's done. */
@Composable
private fun DeleteClubSheet(club: Club, care: ClubCare, close: () -> Unit) {
    // Out here, because what's in a sheet doesn't remember while the phone turns.
    val typed = rememberTextFieldState()
    var tried by rememberSaveable { mutableStateOf<String?>(null) }
    val deleting = rememberSaving("delete the club")
    AppSheet("Delete ${club.name} for everyone?", {
        deleting.left(care.notes::show)
        close()
    }) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Hint("Its discussion, meetings, votes, polls and invites are erased. Members keep their own books and progress.")
            Hint("Type the club's name to confirm.")
        }
        val wrong = if (tried == typed.text.toString()) "Type the club's name exactly to delete it." else null
        FormPart(wrong = wrong ?: (deleting.answer as? Outcome.Failed)?.words) {
            GlassField(typed, club.name, name = "Type the club's name to confirm", enabled = !deleting.busy, wrong = wrong != null, keyboard = KeyboardOptions(KeyboardCapitalization.None, autoCorrectEnabled = false, imeAction = ImeAction.Done))
            PillButton("Delete the club", {
                if (typed.text.toString().asTyped() == club.name.asTyped()) deleting.run(care::delete) else tried = typed.text.toString()
            }, Modifier.fillMaxWidth(), kind = PillKind.Secondary, ink = Theme.colors.danger, working = deleting.busy)
        }
    }
}

private val gaps = Regex("\\s+")

/** An iPhone writes apostrophes and quotes that this phone's keyboard may not have. */
private fun String.asTyped() = replace('‘', '\'').replace('’', '\'').replace('“', '"').replace('”', '"').replace(gaps, " ").trim()
