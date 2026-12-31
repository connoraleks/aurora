package live.bookworms.app.home

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.BareSwitch
import live.bookworms.app.design.Arranged
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.rules.HomeCard
import live.bookworms.rules.HomeOrder

/** The cards Home has on Android so far. The league, friends reading now and your clubs come with their pages. */
internal val Here = listOf(HomeCard.Current, HomeCard.Friends, HomeCard.Week, HomeCard.Also, HomeCard.Next)

/** Those of them you have, in your order. */
internal val HomeOrder.here: List<HomeCard> get() = order.filter { it in Here }

/**
 * Puts Home's cards in your order and switches off those you don't use (ArrangeHomeSheet on the
 * iPhone). Cards only the iPhone and the website have keep their places.
 */
@Composable
internal fun ArrangeHome(home: HomeCards, close: () -> Unit) {
    val known by home.order.collectAsStateWithLifecycle()
    // What changes elsewhere shows until you change something here.
    var changed by rememberSaveable(stateSaver = listSaver<HomeOrder?, String>({ it?.kept().orEmpty() }, { it.home() })) { mutableStateOf(null) }
    /** Whether it started over from the usual one, for the cards of the iPhone and the website too. */
    var usual by rememberSaveable { mutableStateOf(false) }
    fun now() = changed ?: known
    val order = now()
    val saving = rememberSaving("order of your Home")
    val scroll = rememberScrollState()
    AppSheet(
        "Arrange Home",
        close = {
            saving.left(home.notes::show)
            close()
        },
        done = saving.done(false), action = SheetAction("Save", saving.busy) { saving.run { if (now() == known) Outcome.Saved else home.save(now(), all = usual) } }, scroll = scroll,
    ) {
        FormPart(
            "Drag the handles. Your greeting stays at the top. A card with nothing to show, like Up next with an empty list, stays out of the way on its own. It's the same on the iPhone app and the website, which have a few more cards.",
            (saving.answer as? Outcome.Failed)?.words,
        ) {
            GlassPanel(padding = 0.dp) {
                Arranged(
                    { now().here }, { it.label }, scroll, { changed = now().placing(it) },
                    end = { card -> BareSwitch("Show ${card.label}", card !in order.hidden) { changed = now().showing(card, it) } },
                ) { at, card -> Card(at + 1, card, card in order.hidden) }
            }
        }
        TextButton("Back to the usual Home", { changed = HomeOrder(); usual = true }, enabled = order != HomeOrder(), color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
    }
}

@Composable
private fun Card(number: Int, card: HomeCard, hidden: Boolean) = Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
    Text("$number", Modifier.widthIn(min = 16.dp), color = Theme.colors.inkMuted, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(card.label, color = if (hidden) Theme.colors.inkMuted else Theme.colors.ink, style = Theme.body)
        Text(if (hidden) "Hidden from Home" else card.hint, color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}
