package live.bookworms.app.making

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.R
import live.bookworms.app.data.Look
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.ColorRow
import live.bookworms.app.design.Drawings
import live.bookworms.app.design.EvenGrid
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.KeepsakeFace
import live.bookworms.app.design.Lines
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.Part
import live.bookworms.app.design.PictureView
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Segments
import live.bookworms.app.design.ShelfFace
import live.bookworms.app.design.ShelfSample
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.emptyPlace
import live.bookworms.app.friends.FindingFavorites
import live.bookworms.app.friends.latest
import live.bookworms.app.friends.show
import live.bookworms.app.library.Layout
import live.bookworms.app.library.ShelfParts
import live.bookworms.app.library.sampleLabel
import live.bookworms.app.search.authors
import live.bookworms.app.search.icon
import live.bookworms.app.settings.GenreChoices
import live.bookworms.app.theme.Modes
import live.bookworms.app.theme.ReadyThemes
import live.bookworms.app.theme.Sample
import live.bookworms.app.theme.Trying
import live.bookworms.rules.AppTheme
import live.bookworms.rules.FavoriteGenres
import live.bookworms.rules.Mode
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.ThemeChoices
import live.bookworms.rules.TopBooks

/** Genres to tap, and what you're [typing] of your own. */
@Composable
internal fun GenresStep(now: Picks, typing: TextFieldState, model: MakeItYours) = GlassPanel(Modifier.fillMaxWidth()) {
    GenreChoices(
        now.genres, typing, { picked -> model.change { it.copy(genres = FavoriteGenres.picking(it.genres, picked)) } },
        { typed -> FavoriteGenres.adding(now.genres, typed)?.let { all -> model.change { it.copy(genres = all) } } != null },
    )
}

/** Your Top 8 as covers, and the places that are free. */
@Composable
internal fun BooksStep(now: Picks, finding: FindingFavorites, model: MakeItYours, find: () -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
        val full = now.top.size >= TopBooks.MOST
        // Eight covers stay in sight on an open foldable.
        EvenGrid(List(TopBooks.MOST) { it to now.top.getOrNull(it) }, { ACROSS }, { (at, book) -> book?.id ?: at }, gap = 14.dp, under = 16.dp, most = 98.dp) { (at, book) ->
            if (book != null) Favorite(book) { model.change { all -> all.copy(top = all.top.filter { it.id != book.id }) } } else Free(at == now.top.size, find)
        }
        for (title in finding.coming.values) Waiting("Adding $title")
        if (full) Hint("That's all eight. Tap one to swap it out.") else PillButton("Find a book", find, kind = PillKind.Secondary)
    }
}

private const val ACROSS = 4

/** A tap takes it off. */
@Composable
private fun Favorite(book: SpaceBook, remove: () -> Unit) = Box(Modifier.clickable(role = Role.Button, onClick = remove).semantics { contentDescription = "Remove ${book.title}" }) {
    BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.fillMaxWidth().clearAndSetSemantics {}, small = true)
    Box(Modifier.align(Alignment.TopEnd).offset(8.dp, (-8).dp).size(24.dp).background(Theme.card.surfaceRaised, CircleShape).border(1.dp, Theme.card.line, CircleShape), Alignment.Center) {
        Icon(painterResource(R.drawable.close), null, Modifier.size(14.dp), tint = Theme.card.ink)
    }
}

/** A place without a book. All of them lead to one, and the [next] says so. */
@Composable
private fun Free(next: Boolean, find: () -> Unit) = Box(
    Modifier.fillMaxWidth().aspectRatio(2f / 3).then(if (next) Modifier else Modifier.clearAndSetSemantics {}).clip(RoundedCornerShape(6.dp)).clickable(role = Role.Button, onClick = find)
        .semantics { contentDescription = "Add a book" }.emptyPlace(line = if (next) Theme.colors.inkMuted else Theme.colors.lineStrong),
    Alignment.Center,
) { if (next) Icon(painterResource(R.drawable.plus), null, Modifier.size(24.dp), tint = Theme.colors.ink) }

/** Night or Paper, the ready-made themes or two colors of your own, and how your page looks in them. */
@Composable
internal fun ThemeStep(now: Trying, look: Look, wear: (Trying) -> Unit, backdrop: () -> Unit, accent: () -> Unit) {
    GlassPanel(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
            Modes(now, change = wear)
            ReadyThemes(now, change = wear)
            if (ThemeChoices.ready(now.theme) == null) Column {
                ColorRow("Backdrop", now.behind, open = backdrop)
                ColorRow("Accent", AppTheme.accentTone(now.theme, Mode.Night), open = accent)
            }
        }
    }
    Sample(now, now.now.look ?: look)
}

/** Your picture, and the drawings. They all open the one sheet for it with its own Save, so a tap here never replaces a photo by itself. */
@Composable
internal fun PictureStep(parts: MakingParts, open: (drawing: String?) -> Unit) {
    val me by parts.me.collectAsStateWithLifecycle()
    val drawings = Drawings.of(LocalContext.current)
    GlassPanel(Modifier.fillMaxWidth()) {
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
            Avatar(me?.avatarUrl, me?.displayName.orEmpty(), Modifier.size(64.dp).border(1.dp, Theme.card.lineStrong, CircleShape))
            PillButton(if (me?.avatarUrl == null) "Add a picture" else "Change picture", { open(null) }, kind = PillKind.Secondary)
        }
    }
    GlassPanel(Modifier.fillMaxWidth()) {
        Part("Ready-made pictures, in any of eight colors") {
            EvenGrid(drawings.all, { if (it >= 460.dp) 6 else 4 }, { it.picture }, gap = 14.dp, under = 14.dp) { one ->
                PictureView(one, Modifier.clip(CircleShape).clickable(role = Role.Button) { open(one.picture) }.semantics { contentDescription = drawings.label(one) }, decorative = true)
            }
        }
    }
}

/** What your bookcase is made of, with your own books on it, and whether they stand there as covers or spines. */
@Composable
internal fun BookcaseStep(now: Picks, parts: MakingParts, model: MakeItYours) {
    val layout by parts.library.layout.collectAsStateWithLifecycle()
    val books by parts.page.shelf.books.collectAsStateWithLifecycle()
    GlassPanel(Modifier.fillMaxWidth()) { Shelf(now, books.orEmpty(), layout) }
    GlassPanel(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
            ShelfParts(now.shelf) { to -> model.change { it.copy(shelf = it.shelf.copy(style = to.style, back = to.back, edge = to.edge)) } }
            Part("Show books as") { Segments("Show books as", listOf(Layout.Covers, Layout.Spines), layout, { it.label }, pick = parts.library::show) }
        }
    }
}

/** The four you touched last, or the favorites you just picked while your Library is empty, and the first keepsake you set out. */
@Composable
private fun Shelf(now: Picks, books: List<ShelfRow>, layout: Layout) {
    val covers = remember(books, now.top) { books.latest().take(4).map { Triple(it.book.title, it.book.authors.firstOrNull(), it.coverUrl) }.ifEmpty { now.top.take(4).map { Triple(it.title, it.authors.firstOrNull(), it.coverUrl) } } }
    val drawn = layout == Layout.Spines || covers.isEmpty()
    val look = now.shelf.copy(keepsakes = now.shelf.keepsakes.take(1))
    ShelfSample(
        look, Modifier.fillMaxWidth().clearAndSetSemantics {}, look.sampleLabel, start = true,
        things = if (drawn) null else ({
            Row(Modifier.padding(top = 14.dp, start = ShelfFace.Past, end = ShelfFace.Past), Arrangement.spacedBy(10.dp), Alignment.Bottom) {
                for ((title, author, url) in covers) BookCover(title, author, url, Modifier.weight(1f, fill = false).widthIn(max = 52.dp), small = true)
                for (keepsake in look.keepsakes) KeepsakeFace(keepsake, Modifier.size(40.dp, 60.dp))
            }
        }),
    )
}

/** What else there is to make yours. */
internal enum class Place(val title: String, val detail: String, @DrawableRes val icon: Int) {
    Page("Your page", "Your status line, bookplate, favorite authors and more", R.drawable.tab_you),
    Keepsakes("Keepsakes", "Earn them with stamps and set them out among your books", R.drawable.gift),
    Home("Home", "Put its cards in your order, or switch some off", R.drawable.tab_home),
    Finish("When you finish a book", "A stamp, confetti or nothing", R.drawable.seal),
}

@Composable
internal fun MoreStep(open: (Place) -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    Lines(Place.entries, { it }) { place -> OpenRow(place.title, listOf(place.detail), { open(place) }) { TextIcon(place.icon, 24.dp, Theme.colors.accent) } }
}
