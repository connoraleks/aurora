package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.text
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import java.time.ZoneId
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.InviteLink
import live.bookworms.app.data.InviteOption
import live.bookworms.app.data.PendingInvite
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Beside
import live.bookworms.app.design.ClearButton
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.NO_SHARING
import live.bookworms.app.design.Overline
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.Saving
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.copyWords
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.design.shareWords
import live.bookworms.app.friends.NoAnswer
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.friends.PersonRow
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.search.Looking
import live.bookworms.rules.ClubRole
import live.bookworms.rules.Days
import live.bookworms.rules.InviteCodes
import live.bookworms.rules.Person
import live.bookworms.rules.SearchMatch
import live.bookworms.rules.WebLinks
import live.bookworms.rules.Words

/** How long a link can work, in days. */
private val DAYS = listOf(1, 7, 30, 90)

/**
 * Asks people into a club you run (InvitesSheet on the iPhone): your friends, somebody you look
 * for, and links for whoever isn't here yet. Only the owner makes admins. What you are in the club
 * is [clubs]' to say.
 */
@Composable
internal fun InvitePeopleSheet(model: ClubInvites, clubs: ClubStore, close: () -> Unit) {
    val lists by clubs.lists.collectAsStateWithLifecycle()
    val unknown by clubs.trouble.collectAsStateWithLifecycle()
    val links by model.links.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, clubs, life) {
        life.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            launch { clubs.load() }
            model.load()
        }
    }
    val scope = rememberCoroutineScope()
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val does: (suspend () -> Outcome) -> Unit = { change -> scope.launch { (change() as? Outcome.Failed)?.let { problem = it.words } } }
    val saving = rememberSaving("make an invite link")
    // Out here, because what's in a sheet doesn't remember while the phone turns.
    val text = rememberTextFieldState()
    var admin by rememberSaveable { mutableStateOf(false) }
    var days by rememberSaveable { mutableIntStateOf(7) }
    var ending by rememberSaveable { mutableStateOf<String?>(null) }
    // What was looked for the last time the sheet was open is gone from the box.
    LaunchedEffect(model) { model.look(text.text.toString()) }
    AppSheet("Invite people", {
        // It's on the account, so the next look finds it.
        saving.told()
        close()
    }, way = "Close", full = true) {
        val role = lists?.clubs?.let { all -> all.find { it.id == model.clubId }?.role ?: ClubRole.Member }
        when {
            role == null -> unknown?.let { NotLoaded(it, "this club") { clubs.load(force = true) } } ?: WhenSlow { Waiting("Loading the club") }
            !role.isAdmin -> EmptyNote("Only club admins can invite people.")
            else -> {
                val trouble by model.trouble.collectAsStateWithLifecycle()
                val people by model.people.collectAsStateWithLifecycle()
                trouble?.takeIf { links != null || people.options != null }?.let { OutOfDate(it, what = "invites", whose = "the club's") }
                AskPeople(model, people, text, does)
                MakeLink(role == ClubRole.Owner, admin, { admin = it }, days, { days = it }, saving) { model.make(if (admin && role == ClubRole.Owner) ClubRole.Admin else ClubRole.Member, days) }
                val all = links
                when {
                    all == null -> trouble?.let { NotLoaded(it, "the club's links") { model.load() } } ?: WhenSlow { Waiting("Loading the club's links") }
                    all.isEmpty() -> EmptyNote("No active links", "Create one and share it. Anyone with it can join until it expires.")
                    else -> Links(all, { problem = it }) { ending = it.id }
                }
            }
        }
    }
    links?.find { it.id == ending }?.let { link -> Question("Revoke this link?", "Revoke", { does { model.revoke(link) } }, "Nobody can join with it anymore.") { ending = null } }
    problem?.let { Problem(it) { problem = null } }
}

/** Your friends, or who you look for, and those who haven't answered yet. */
@Composable
private fun AskPeople(model: ClubInvites, people: Invitable, text: TextFieldState, does: (suspend () -> Outcome) -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    val keys = LocalFocusManager.current
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Hint("Pick a friend or find someone by name. They'll get an invite to accept or decline.")
        GlassField(
            text, "Search by name or @username", keyboard = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search),
            onChange = { model.look(text.text.toString()) }, onSubmit = { keys.clearFocus() },
            start = { TextIcon(R.drawable.tab_search, 20.dp, Theme.card.inkMuted) },
            end = { if (text.text.isNotEmpty()) ClearButton { text.clearText() } },
        )
        val searching = people.words.length >= SearchMatch.MIN_QUERY
        val options = people.options
        val trouble by model.trouble.collectAsStateWithLifecycle()
        when {
            !options.isNullOrEmpty() -> Lines(options, { it.person.id }) { Option(it, searching, it.person.id in people.sending) { who -> does { model.invite(who) } } }
            people.are == Looking.Failed -> NoAnswer(model::again)
            people.are == Looking.Loading -> Waiting("Looking for people")
            searching -> Said("Nobody found by that name. If they're not on Book Worms yet, send them a link.")
            options != null -> Said("Add friends and they'll show up here. You can also search for anyone by name.")
            else -> trouble?.let { NotLoaded(it, "who you can invite") { model.load() } } ?: WhenSlow { Waiting("Loading your friends") }
        }
        if (people.pending.isNotEmpty()) Column {
            Overline("Waiting for an answer")
            Lines(people.pending, { it.person.id }) { Asked(it, it.person.id in people.sending) { does { model.cancel(it) } } }
        }
    }
}

@Composable
private fun Said(words: String) = Hint(words, Modifier.semantics { liveRegion = LiveRegionMode.Polite })

/** That they're a friend is said only among others. */
@Composable
private fun Option(option: InviteOption, searching: Boolean, sending: Boolean, invite: (Person) -> Unit) = with(option) {
    PersonRow(person, null, "@${person.username}${if (friend && searching) " · friend" else ""}") {
        val why = state.label
        if (why != null) Text(why, color = Theme.colors.inkMuted, style = Theme.footnote)
        else SmallPill(if (sending) "Inviting…" else "Invite", { invite(person) }, says = "${if (sending) "Inviting" else "Invite"} ${person.displayName}", enabled = !sending, strong = true)
    }
}

@Composable
private fun Asked(invite: PendingInvite, going: Boolean, cancel: () -> Unit) =
    PersonRow(invite.person, null) { SmallPill("Cancel", cancel, says = "Cancel ${invite.person.displayName}", enabled = !going) }

/** A new link, for as long as you say. */
@Composable
private fun MakeLink(owner: Boolean, admin: Boolean, pickAdmin: (Boolean) -> Unit, days: Int, pickDays: (Int) -> Unit, saving: Saving, make: suspend () -> Outcome) = GlassPanel(Modifier.fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("Invite with a link", Modifier.semantics { heading() }, style = Theme.display(20))
            Hint("For people who aren't on Book Worms yet. Anyone with the link can join.")
        }
        if (owner) Named("Joins as") { Segments(it, listOf(false, true), admin, { if (it) "Admin" else "Member" }, pick = pickAdmin) }
        Named("Expires") { Segments(it, DAYS, days, { Words.counted(it, "day") }, pick = pickDays) }
        FormPart(wrong = (saving.answer as? Outcome.Failed)?.words) {
            PillButton("Create invite link", { saving.run(make) }, Modifier.fillMaxWidth(), working = saving.busy)
        }
    }
}

/** What's picked, said above it. */
@Composable
private fun Named(name: String, choices: @Composable (String) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
    Overline(name)
    choices(name)
}

/** Every link that still works. */
@Composable
private fun Links(all: List<InviteLink>, say: (String) -> Unit, revoke: (InviteLink) -> Unit) {
    var copied by rememberSaveable { mutableStateOf<String?>(null) }
    for (link in all) key(link.id) { Link(link, copied == link.id, { copied = link.id }, say) { revoke(link) } }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Link(link: InviteLink, copied: Boolean, copy: () -> Unit, say: (String) -> Unit, end: () -> Unit) = GlassPanel(Modifier.fillMaxWidth(), padding = 16.dp) {
    val context = LocalContext.current
    val code = InviteCodes.format(link.code)
    val address = WebLinks.join(link.code)
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Beside(Modifier.fillMaxWidth(), under = 4.dp) {
                SelectionContainer { Text(code, style = Theme.body.copy(fontSize = 20.sp, lineHeight = 26.sp, fontFamily = FontFamily.Monospace, fontWeight = FontWeight.SemiBold)) }
                if (link.role == ClubRole.Admin) ClubTag("admin", strong = true)
            }
            Text(about(link), color = Theme.colors.inkMuted, style = Theme.footnote)
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            SmallPill("Share", { if (!context.shareWords("Join my book club on Book Worms\n$address")) say(NO_SHARING) }, icon = R.drawable.share, says = "Share $code", strong = true)
            SmallPill(if (copied) "Copied" else "Copy link", {
                context.copyWords(address)
                copy()
            }, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, says = if (copied) "Copied" else "Copy link $code")
            SmallPill("Revoke", end, says = "Revoke $code")
        }
    }
}

/** "Expires Jan 7 · 2 of 5 used" */
private fun about(link: InviteLink): String = listOfNotNull(
    if (link.forShare) "Made with Share" else null, "Expires ${Days.shortDay(Days.dayKey(link.expiresAt, ZoneId.systemDefault().id))}", link.most?.let { "${link.used} of $it used" } ?: "${link.used} used",
).joinToString(" · ")
