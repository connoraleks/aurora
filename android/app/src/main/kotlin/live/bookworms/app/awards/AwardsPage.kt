package live.bookworms.app.awards

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.launch
import live.bookworms.app.data.AwardSummary
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.discover.OnTheirWay
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.shell.LongPage
import live.bookworms.rules.Awards

/** From here two awards stand beside each other. */
private val Two = 612.dp

/** Every award with its newest winner, each leading to its own page (AwardsView on the iPhone). */
@Composable
fun AwardsPage(model: AwardsModel, open: (slug: String, name: String) -> Unit, back: () -> Unit) {
    val state by model.state.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.load() } }
    val scope = rememberCoroutineScope()
    val large = Theme.largeText
    LongPage(back, "Book awards", again = model::load) { width ->
        item("about") { Hint("Winners and nominees, year by year. Find one you haven't read.") }
        val awards = state.awards
        when {
            awards != null -> for ((group, those) in awards.groupBy { it.group }) {
                item("group $group") { Text(group, Modifier.semantics { heading() }, style = Theme.display(22)) }
                items(those.chunked(if (width >= Two && !large) 2 else 1), { row -> row.first().slug }) { row ->
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        for (award in row) AwardCard(award, Modifier.weight(1f)) { open(award.slug, award.name) }
                        if (row.size == 1 && width >= Two && !large) Spacer(Modifier.weight(1f))
                    }
                }
            }
            state.failed -> item("failed") { EmptyNote("Couldn't load the awards", "Check your connection and try again.") { SmallPill("Try again", { scope.launch { model.load() } }) } }
            else -> item("waiting") { OnTheirWay("Finding winners…") }
        }
    }
}

@Composable
private fun AwardCard(award: AwardSummary, modifier: Modifier, open: () -> Unit) = GlassPanel(modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).clickable(role = Role.Button, onClick = open), corner = 20.dp, padding = 14.dp) {
    val book = award.latest?.item?.candidate
    Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        if (book != null && !Theme.largeText) Box(Modifier.clearAndSetSemantics {}) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(60.dp)) }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(award.name, style = Theme.display(18))
            SmallPrint(award.about)
            award.latest?.let { latest ->
                Text(
                    buildAnnotatedString {
                        withStyle(SpanStyle(color = Theme.colors.accent, fontWeight = FontWeight.SemiBold)) { append("${latest.year}") }
                        append(" ${latest.item.candidate.title}")
                    },
                    style = Theme.callout,
                )
            }
            if (award.read > 0) SmallPrint(Awards.readLine(award.read, award.total))
        }
    }
}
