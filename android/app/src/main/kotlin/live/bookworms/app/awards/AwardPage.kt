package live.bookworms.app.awards

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.flow.map
import live.bookworms.app.R
import live.bookworms.app.data.AwardAnswer
import live.bookworms.app.data.BookDetails
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.Hint
import live.bookworms.app.design.NO_BROWSER
import live.bookworms.app.design.Problem
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.openLink
import live.bookworms.app.discover.OnTheirWay
import live.bookworms.app.discover.Shown
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.discover.SuggestionDoors
import live.bookworms.app.discover.WithMoves
import live.bookworms.app.discover.suggestions
import live.bookworms.app.shell.LongPage
import live.bookworms.rules.Awards

/** One award: what it is, which prize and decade, how many of its winners you've read, and the books in Discover's own rows (AwardView on the iPhone). */
@Composable
fun AwardPage(model: AwardModel, name: String, doors: SuggestionDoors, back: () -> Unit) {
    Shown(model.list)
    val award by model.award.collectAsStateWithLifecycle()
    val choice by model.choice.collectAsStateWithLifecycle()
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    WithMoves(model.list, doors) { moves ->
        LongPage(back, award?.name ?: name, again = { model.list.load().join() }) {
            award?.let { item("head") { Head(it, choice, model) { words -> problem = words } } }
            val rows = moves.now.rows
            when {
                rows == null -> item("waiting") {
                    if (moves.now.failed) EmptyNote("Couldn't load these books", "Check your connection and try again.") { SmallPill("Try again", { model.list.load() }) } else OnTheirWay("Finding books…")
                }
                rows.isEmpty() -> item("empty") { EmptyNote("No books here yet", "Try another prize or decade.") }
                else -> suggestions(moves)
            }
        }
    }
    problem?.let { Problem(it) { problem = null } }
}

@Composable
private fun Head(award: AwardAnswer, choice: AwardChoice, model: AwardModel, say: (String) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
    val context = LocalContext.current
    Column {
        Hint(award.about)
        if (award.site.startsWith("https://")) CardAction("Official site") { if (!context.openLink(award.site)) say(NO_BROWSER) }
    }
    Segments("Show", listOf(false, true), choice.winners, { if (it) "All winners" else "Year by year" }, Modifier.widthIn(max = 480.dp)) { model.show(winners = it) }
    val decades = !choice.winners && award.decades.size > 1
    if (award.categories.size > 1 || decades) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            // What's picked shows at once, and the books follow.
            if (award.categories.size > 1) Pick("Prize", award.categories, award.categories.find { it.slug == (choice.category ?: award.category) }, { it.name }) { model.prize(it.slug) }
            if (decades) Pick("Decade", award.decades, choice.decade ?: award.decade, { "${it}s" }, model::decade)
        }
    }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        SmallPrint(Awards.readLine(award.read, award.total))
        ProgressLine(100.0 * award.read / maxOf(1, award.total), Modifier.widthIn(max = 360.dp).clearAndSetSemantics {})
    }
}

/** A pill with what's picked, which opens the others. */
@Composable
private fun <T> Pick(what: String, all: List<T>, picked: T?, label: (T) -> String, pick: (T) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val now = picked?.let(label) ?: what
    Box {
        SmallPill(now, { open = true }, after = R.drawable.sort, says = "$what: $now")
        ChoiceMenu(open, { open = false }, all.map { Choice(label(it), if (it == picked) R.drawable.check else null) { pick(it) } })
    }
}

/** What a book won and was up for, each leading to that year's list (BookAwardLines on the iPhone). */
@Composable
internal fun BookAwardLines(awards: List<BookDetails.Award>, open: (BookDetails.Award) -> Unit) = Column(Modifier.fillMaxWidth()) {
    for (award in awards) {
        Row(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button) { open(award) }.heightIn(min = 48.dp).padding(vertical = 6.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            TextIcon(if (award.won) R.drawable.star_filled else R.drawable.star, 16.dp, if (award.won) Theme.colors.accent else Theme.colors.inkFaint)
            Text(award.text, Modifier.weight(1f), color = Theme.colors.ink, style = Theme.callout)
            Chevron()
        }
    }
}
