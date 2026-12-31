package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import live.bookworms.app.R
import live.bookworms.app.book.ReportSheet
import live.bookworms.app.data.Someone
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.RoundButton
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Old
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.Person
import live.bookworms.rules.Words

/** What lies over the page. */
private enum class Asking { Unfriend, Block, Report }

/**
 * Somebody else's page (PersonView on the iPhone): who they are, where you stand, and in the menu
 * what's seldom done. Once they're blocked there's no page, and [leave] closes it wherever it's open.
 */
@Composable
fun PersonPage(model: PersonModel, store: FriendStore, leave: () -> Unit, back: () -> Unit) {
    val known by model.page.collectAsStateWithLifecycle()
    val lists by store.lists.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.load() } }
    Shown(store)
    var asking by rememberSaveable { mutableStateOf<Asking?>(null) }
    val saving = rememberSaving("person")
    // What you said yes to comes after what's still being saved, and isn't dropped for it.
    val sure = rememberSaving("person sure")
    val busy = saving.busy || sure.busy
    val who = known.who
    val stands = known.met?.let { lists?.standing(it.id) }
    val blocked = stands == Standing.Blocked && !busy
    LaunchedEffect(blocked) { if (blocked) leave() }
    SubPage(back, again = { model.load(); store.load(force = true) }, end = if (who == null) null else ({ More(stands is Standing.Friend) { asking = it } })) {
        when {
            who != null -> {
                known.old?.let { OutOfDate(it, what = "page", whose = "their") }
                Header(who, stands, busy, Steps(
                    add = { saving.run { store.add(who.person) } },
                    accept = { saving.run { model.accept(who.person) } },
                    end = { saving.run { store.end(who.person) } },
                ))
            }
            known.gone -> EmptyNote("Profile not found", "They may have changed their username.")
            known.old != null -> EmptyNote(if (known.old == Old.Offline) "You're not connected. Connect to see this page." else "Couldn't load this page.") { SmallPill("Try again", model::again) }
            else -> WhenSlow { Waiting("Loading their page") }
        }
    }
    if (who != null) when (asking) {
        Asking.Unfriend -> Question("Unfriend ${who.person.displayName}?", "Unfriend", { sure.run { store.end(who.person) } }, "They aren't told, and you can add them again later.") { asking = null }
        Asking.Block -> Question("Block ${who.person.displayName}?", "Block", { sure.run { store.block(who.person) } }, "You won't see each other anywhere in Book Worms, and any friendship ends. They aren't told.") { asking = null }
        Asking.Report -> ReportSheet("Report ${who.person.displayName}", { reason, details -> model.report(who.person, reason, details) }) { asking = null }
        null -> {}
    }
    listOf(saving, sure).firstNotNullOfOrNull { made -> (made.answer as? Outcome.Failed)?.let { made to it } }?.let { (made, failed) -> Problem(failed.words) { made.told() } }
}

@Composable
private fun More(friend: Boolean, ask: (Asking) -> Unit) = Box {
    var open by remember { mutableStateOf(false) }
    RoundButton(R.drawable.more, "More", { open = true })
    ChoiceMenu(open, { open = false }, listOfNotNull(
        if (friend) Choice("Unfriend", R.drawable.no_person) { ask(Asking.Unfriend) } else null,
        Choice("Report", R.drawable.flag, apart = friend) { ask(Asking.Report) },
        Choice("Block", R.drawable.shield, danger = true) { ask(Asking.Block) },
    ))
}

private class Steps(val add: () -> Unit, val accept: () -> Unit, val end: () -> Unit)

/** Their picture and name, what they say of themselves, and your next step with them. */
@Composable
private fun Header(who: Someone, stands: Standing?, busy: Boolean, steps: Steps) = GlassPanel(Modifier.fillMaxWidth(), corner = 28.dp, padding = 18.dp) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        val top = @Composable {
            Avatar(who.person.avatarUrl, who.person.displayName, Modifier.size(84.dp))
            Names(who.person)
        }
        if (Theme.largeText) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { top() } else Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) { top() }
        who.bio?.let { Text(it, color = Theme.colors.inkMuted) }
        if (who.clubs.isNotEmpty()) Text("You're both in ${Words.listed(who.clubs)}.", color = Theme.colors.inkMuted, style = Theme.callout)
        NextSteps(who, stands, busy, steps)
    }
}

@Composable
private fun Names(person: Person) = Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
    Text(person.displayName, Modifier.semantics { heading() }, style = Theme.display(30))
    Text("@${person.username}", color = Theme.colors.inkMuted, style = Theme.callout)
}

/** Nothing when you're friends, or aren't and they take no requests. */
@Composable
private fun NextSteps(who: Someone, stands: Standing?, busy: Boolean, steps: Steps) {
    val across = Modifier.fillMaxWidth()
    when (stands) {
        is Standing.AsksYou -> Beside(across, equal = true) {
            PillButton("Accept request", steps.accept, across, enabled = !busy)
            PillButton("Decline", steps.end, across, PillKind.Secondary, enabled = !busy)
        }
        // One that's still on its way can't be taken back yet.
        is Standing.Asked -> PillButton("Cancel request", steps.end, across, PillKind.Secondary, enabled = !busy && stands.id != null)
        Standing.None -> if (who.takesRequests) PillButton("Add friend", steps.add, across, enabled = !busy)
        is Standing.Friend, Standing.Blocked, Standing.Unknown, null -> {}
    }
}
