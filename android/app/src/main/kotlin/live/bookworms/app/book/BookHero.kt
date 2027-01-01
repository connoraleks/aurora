package live.bookworms.app.book

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import live.bookworms.app.R
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CoverPencil
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.rules.BookWords
import live.bookworms.rules.Comics
import live.bookworms.rules.HeadlineRating
import live.bookworms.rules.Words

/** The cover, which a tap changes when [onCover] is there, and beside it what the book is: its genres, title, authors, year and length, and what readers give it. */
@Composable
internal fun BookHero(state: BookState, tags: TagMoves?, wide: Boolean, onRating: () -> Unit, author: (name: String) -> Unit, genre: (slug: String) -> Unit, modifier: Modifier = Modifier, onCover: (() -> Unit)? = null) {
    // Large text gets the width of the page, with the cover over it.
    val stacked = Theme.largeText
    val cover = @Composable {
        val art = @Composable { BookCover(state.title, state.authors.firstOrNull(), state.coverUrl, Modifier.width(if (wide || stacked) 140.dp else 112.dp)) }
        if (onCover == null) art() else CoverTap("Choose cover art", onCover) {
            Box {
                art()
                // At the top: a cover drawn from the title has its words at the foot.
                CoverPencil(Modifier.align(Alignment.TopEnd).padding(6.dp))
            }
        }
    }
    if (stacked) {
        Column(modifier.fillMaxWidth().padding(bottom = 4.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            cover()
            About(state, tags, wide, onRating, author, genre)
        }
    } else {
        Row(modifier.fillMaxWidth().padding(bottom = 4.dp), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            cover()
            About(state, tags, wide, onRating, author, genre, Modifier.weight(1f))
        }
    }
}

@Composable
private fun About(state: BookState, tags: TagMoves?, wide: Boolean, onRating: () -> Unit, author: (name: String) -> Unit, genre: (slug: String) -> Unit, modifier: Modifier = Modifier) {
    val colors = Theme.colors
    val details = state.details
    Column(modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        val kind = Comics.kindLabel(state.comicKind)
        val genres = details?.genres.orEmpty().take(3)
        if (kind != null || genres.isNotEmpty()) {
            FlowRow(Modifier.padding(bottom = 2.dp), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (kind != null) Tag(kind)
                for (one in genres) {
                    Box(Modifier.reaching().clickable(onClickLabel = "Find more of it", role = Role.Button) { genre(one.slug) }.defaultMinSize(48.dp, 48.dp), contentAlignment = Alignment.Center) { Tag(one.label, Modifier.seen()) }
                }
            }
        }
        Text(state.title, Modifier.semantics { heading() }, style = Theme.display(if (wide) 30 else 24))
        if (state.authors.isNotEmpty()) AuthorNames(state.authors, author)
        BookWords.meta(details?.publishedYear, details?.pageCount, details?.chapterCount, details?.audioSeconds)?.let { Text(it, color = colors.inkMuted, style = Theme.footnote) }
        if (state.private == true) {
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                TextIcon(R.drawable.lock, 16.dp, colors.inkMuted)
                Text("Private: only you see this book", color = colors.inkMuted, style = Theme.footnote.copy(fontWeight = FontWeight.Medium))
            }
        }
        state.ratings?.rated()?.let(BookWords::headlineRating)?.let { Headline(it, onRating) }
        if (tags != null) TagRibbons(tags)
    }
}

/** Each name opens that author's page. */
@Composable
internal fun AuthorNames(authors: List<String>, open: (name: String) -> Unit) = FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
    authors.forEachIndexed { i, name ->
        Box(
            Modifier.reaching().clickable(onClickLabel = "Open this author's books", onClick = { open(name) }).semantics { contentDescription = name; role = Role.Button }.defaultMinSize(48.dp, 48.dp),
            contentAlignment = Alignment.CenterStart,
        ) {
            Text(
                buildAnnotatedString {
                    withStyle(SpanStyle(textDecoration = TextDecoration.Underline)) { append(name) }
                    if (i < authors.lastIndex) append(",")
                },
                Modifier.seen().clearAndSetSemantics {}, color = Theme.colors.inkMuted, style = Theme.callout,
            )
        }
    }
}

/** A genre, what kind of comic it is, or what holds for a quote. */
@Composable
internal fun Tag(label: String, modifier: Modifier = Modifier) = OnCard {
    Text(
        label, modifier.background(Theme.card.surface, CircleShape).border(1.dp, Theme.card.line, CircleShape).padding(horizontal = 10.dp, vertical = 4.dp),
        color = Theme.colors.ink, style = Theme.footnote.copy(fontSize = 12.sp, lineHeight = 16.sp, fontWeight = FontWeight.Medium),
    )
}

/** "★ 4.1 (12.4k)". A tap opens what readers say. */
@Composable
private fun Headline(rating: HeadlineRating, open: () -> Unit) {
    val says = "${BookWords.stars(rating.average)} stars from ${Words.formatCount(rating.count)} ratings on ${rating.source}"
    Row(
        Modifier.reaching().clip(RoundedCornerShape(12.dp)).clickable(onClick = open).heightIn(min = 48.dp).widthIn(min = 48.dp).clearAndSetSemantics {
            contentDescription = says
            role = Role.Button
            onClick { open(); true }
        },
        horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Text("★ ${BookWords.stars(rating.average)}", Modifier.seen(), color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        Text("(${BookWords.compactCount(rating.count)})", color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}
