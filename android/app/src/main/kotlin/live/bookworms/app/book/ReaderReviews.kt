package live.bookworms.app.book

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.ReaderReview
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Beside
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Stars
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.reaching
import live.bookworms.rules.Percent
import live.bookworms.rules.Reviews
import live.bookworms.rules.Words

/** Reviews that show before you ask for all. */
private const val SHOWN = 3

/** What friends and clubmates made of the book, the latest first. */
@Composable
internal fun ReaderReviews(reviews: List<ReaderReview>, report: (ReaderReview) -> Unit, modifier: Modifier = Modifier) = TitledCard("With your people", modifier) {
    var all by rememberSaveable { mutableStateOf(false) }
    Column {
        (if (all) reviews else reviews.take(SHOWN)).forEachIndexed { i, review ->
            if (i > 0) RowDivider(Modifier.padding(vertical = 14.dp))
            key(review.user.id) { Reader(review) { report(review) } }
        }
        if (reviews.size > SHOWN) ShowAll(all, reviews.size) { all = !all }
    }
}

@Composable
private fun Reader(review: ReaderReview, report: () -> Unit) {
    val colors = Theme.colors
    val words = review.review.orEmpty()
    val first = Words.firstName(review.user.displayName)
    // Asked to see it all the same, past your own shield and then past the reader's warning.
    var past by rememberSaveable { mutableStateOf(false) }
    var revealed by rememberSaveable { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Avatar(review.user.avatarUrl, review.user.displayName, Modifier.size(36.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Beside(Modifier.fillMaxWidth(), under = 4.dp) {
                Text(buildAnnotatedString {
                    withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) { append(review.user.displayName) }
                    if (!review.waits) append(" ${Reviews.line(review.status, words.isNotEmpty())}")
                }, style = Theme.callout)
                review.rating?.let { Stars(it, Modifier.semantics { contentDescription = Words.formatStars(it) }) }
            }
            Reviews.tags(review.moods, review.pace)?.let { Text(it, color = colors.inkMuted, style = Theme.footnote) }
            val percent = review.myPercent
            when {
                review.waits -> Text(Reviews.waits(first), color = colors.inkMuted, style = Theme.footnote)
                words.isEmpty() -> {}
                percent != null && !past -> Column(
                    Modifier.fillMaxWidth().background(colors.surfaceSunken, RoundedCornerShape(14.dp)).border(1.dp, colors.line, RoundedCornerShape(14.dp)).padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Text(Reviews.shield(Percent.text(percent), first, words = true), color = colors.inkMuted, style = Theme.footnote)
                    SmallPill("Show anyway", { past = true })
                }
                review.hasSpoilers && !revealed -> TextButton("Contains spoilers. Show review", { revealed = true }, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
                else -> Text(words, color = colors.inkMuted, style = Theme.callout)
            }
            if (words.isNotEmpty()) TextButton("Report review", report, Modifier.reaching(), style = Theme.footnote)
        }
    }
}
