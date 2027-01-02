package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import java.time.Instant
import live.bookworms.app.data.Someone
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.BookplateView
import live.bookworms.app.design.CoverCard
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.rules.BigNumber
import live.bookworms.rules.PageStatus
import live.bookworms.rules.ProfilePicture
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.WordFilter

private val Inset = 18.dp
private val BannerHeight = 116.dp
private val OnBanner = 88.dp

/** How much of the picture hangs below the banner's end. The name starts under them. */
private const val HANGING = 0.55f

/**
 * The card at the top of a page: who it is, what they say of themselves, how much they've read, and
 * what you can do ([under]). With covers enough ([banner]) they run behind its top and the picture
 * stands on them. [covers]: swear words are covered.
 */
@Composable
internal fun PageHeader(who: Someone, banner: List<SpaceBook>, numbers: List<BigNumber>, covers: Boolean, now: Instant, open: (BigNumber.Opens) -> Unit, club: (id: String) -> Unit, under: @Composable () -> Unit) {
    val over = banner.isNotEmpty()
    CoverCard(banner, BannerHeight) {
        Column(Modifier.fillMaxWidth().padding(Inset).padding(top = if (over) BannerHeight - OnBanner * HANGING - Inset else 0.dp), Arrangement.spacedBy(12.dp)) {
            val top = @Composable {
                Picture(who, over)
                Names(who)
            }
            if (over || Theme.largeText) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { top() } else Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) { top() }
            who.space.status?.let { Status(it, covers, now) }
            who.bio?.let { Text(it, color = Theme.colors.inkMuted) }
            if (who.clubs.isNotEmpty()) FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), itemVerticalAlignment = Alignment.CenterVertically) {
                Text("You're both in", color = Theme.colors.inkMuted, style = Theme.callout)
                for (one in who.clubs) SmallPill(one.name, { club(one.id) })
            }
            if (numbers.isNotEmpty()) BigNumbers(numbers, open)
            under()
        }
    }
}

/** Over the covers it's larger, and ringed in the page's accent. A bookplate stands there by itself, whatever its shape. */
@Composable
private fun Picture(who: Someone, over: Boolean) {
    val plate = who.bookplate
    if (plate != null && ProfilePicture.plateStandsFor(who.person.avatarUrl)) return BookplateView(plate, Modifier.size(if (over) OnBanner else 76.dp), owner = who.person.displayName)
    val ring = Theme.colors.accent.copy(alpha = 0.55f)
    val stands = if (!over) Modifier.size(76.dp) else Modifier.size(OnBanner)
        .dropShadow(CircleShape, Shadow(radius = 16.dp, color = Color.Black, offset = DpOffset(0.dp, 6.dp), alpha = 0.4f))
        .drawWithContent {
            drawContent()
            drawCircle(ring, style = Stroke(3.dp.toPx()))
        }
    Avatar(who.person.avatarUrl, who.person.displayName, stands)
}

@Composable
private fun Names(who: Someone) = Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
    Text(who.person.displayName, Modifier.semantics { heading() }, style = Theme.display(30))
    Text("@${who.person.username}", color = Theme.colors.inkMuted, style = Theme.callout)
}

/** "Ch. 32, do not talk to me", like an away message. */
@Composable
private fun Status(status: PageStatus, covers: Boolean, now: Instant) {
    val words = WordFilter.shown(status.text, covers)
    val age = status.age(now)
    val dot = Theme.colors.accent
    val line = Theme.body.lineHeight
    val aged = @Composable { modifier: Modifier -> if (age != null) Text(age, modifier, color = Theme.colors.inkMuted, style = Theme.footnote) }
    val under = Theme.largeText
    Column(
        Modifier.clearAndSetSemantics { contentDescription = listOfNotNull("Status: $words", age).joinToString(". ") }
            // Beside the first line, however large.
            .drawBehind { drawCircle(dot, 4.5.dp.toPx(), Offset(4.5.dp.toPx(), line.toPx() / 2)) }.padding(start = 17.dp),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(words, Modifier.weight(1f, fill = false).alignByBaseline(), style = Theme.body.copy(fontStyle = FontStyle.Italic))
            if (!under) aged(Modifier.alignByBaseline())
        }
        if (under) aged(Modifier)
    }
}

/** A section's title straight on the page, with a short bar in the page's accent. What stands at the [end] is about all of it. */
@Composable
internal fun PageTitle(words: String, modifier: Modifier = Modifier, end: (@Composable () -> Unit)? = null) = Row(modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
    val accent = Theme.colors.accent
    val style = Theme.display(26)
    val bar: Dp = 5.dp
    Text(
        words,
        Modifier.weight(1f).semantics { heading() }.drawBehind {
            val high = style.fontSize.toPx() * 0.8f
            drawRoundRect(accent, Offset(0f, (size.height - high) / 2), Size(bar.toPx(), high), CornerRadius(bar.toPx() / 2))
        }.padding(start = bar + 10.dp),
        style = style,
    )
    end?.invoke()
}
