package live.bookworms.app.author

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.text
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.AuthorAnswer
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.CoverGrid
import live.bookworms.app.design.CoverMark
import live.bookworms.app.design.CoverPlus
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Hold
import live.bookworms.app.design.LinkText
import live.bookworms.app.design.NO_BROWSER
import live.bookworms.app.design.NO_SHARING
import live.bookworms.app.design.Overline
import live.bookworms.app.design.Problem
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Stars
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.bleeds
import live.bookworms.app.design.coverWidth
import live.bookworms.app.design.openLink
import live.bookworms.app.design.shareWords
import live.bookworms.app.library.Adding
import live.bookworms.app.library.Held
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.key
import live.bookworms.app.search.CatalogMoves
import live.bookworms.app.search.GoogleCredit
import live.bookworms.app.search.addingChoices
import live.bookworms.app.search.sharing
import live.bookworms.app.shell.AuthorKey
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.AuthorNumbers
import live.bookworms.rules.AuthorPage
import live.bookworms.rules.AuthorSearch
import live.bookworms.rules.AuthorSeries
import live.bookworms.rules.AuthorSort
import live.bookworms.rules.AuthorTile
import live.bookworms.rules.FoundBook
import live.bookworms.rules.SearchMatch
import live.bookworms.rules.UpNext
import live.bookworms.rules.WebLinks
import live.bookworms.rules.Words

/** What a tap does with a book on the page. [busy] holds the keys of the ones being added or opened. */
private class TileMoves(val catalog: CatalogMoves, val open: (AuthorTile) -> Unit, val want: (AuthorTile) -> Unit) {
    fun busy(tile: AuthorTile) = tile.candidate?.key in catalog.busy

    /** Your copy of it. */
    fun copy(tile: AuthorTile): ShelfRow? = tile.bookId?.let { catalog.copy(FoundBook(tile.title, bookId = it)) }
}

/**
 * An author, as your place in their books (AuthorView on the iPhone): who they are and your numbers
 * with them, the one to read next, each series with yours ticked off, and the ones that stand alone.
 */
@Composable
fun AuthorScreen(model: AuthorModel, adding: Adding, open: (bookId: String) -> Unit, back: () -> Unit) {
    val state by model.state.collectAsStateWithLifecycle()
    val busy by adding.busy.collectAsStateWithLifecycle()
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val space = state.space
    val moves = TileMoves(
        CatalogMoves(
            emptySet(), busy, adding::copy, open = { found -> scope.launch { adding.open(found) { problem = it }?.let(open) } }, share = sharing(adding) { problem = it },
            put = { found, status, onto -> scope.launch { (adding.add(found, status, onto = onto) as? Outcome.Failed)?.let { problem = it.words } } },
        ),
        open = { tile ->
            val found = tile.candidate
            if (found == null) tile.bookId?.let(open) else scope.launch { adding.open(found) { problem = it }?.let(open) }
        },
        want = { tile -> tile.candidate?.let { found -> scope.launch { (adding.add(found, "want_to_read") as? Outcome.Failed)?.let { problem = it.words } } } },
    )
    SubPage(back, again = model::load) {
        Header(model.author, state, { model.setFavorite(it) { words -> problem = words } }) { problem = it }
        space.upNext?.let { UpNextCard(it, moves) }
        for (series in space.series) key(series.key) { SeriesCard(series, moves) }
        state.answer?.friends?.let { FriendsCard(it) }
        if (space.standalone.isNotEmpty()) BooksCard(if (space.series.isEmpty()) "Books" else "On their own", space.standalone, moves)
        state.note?.let { Hint(it, Modifier.padding(horizontal = 20.dp).semantics { liveRegion = LiveRegionMode.Polite }) }
        if (state.failed) Box(Modifier.padding(horizontal = 20.dp)) { CardAction("Try again") { scope.launch { model.load() } } }
        state.answer?.let { Box(Modifier.padding(horizontal = 20.dp)) { GoogleCredit(it.books) } }
    }
    problem?.let { Problem(it) { problem = null } }
}

/** Their photo hanging into a band of their covers, when they lived, a short bio, your numbers with them, and Favorite and Share. */
@Composable
private fun Header(author: AuthorKey, state: AuthorState, favorite: (Boolean) -> Unit, say: (String) -> Unit) = GlassPanel(Modifier.fillMaxWidth(), padding = 0.dp) {
    val known = state.answer?.author
    val key = known?.openLibraryKey ?: author.openLibraryKey
    val banner = state.space.banner
    val context = LocalContext.current
    val photo = @Composable { modifier: Modifier -> Avatar(known?.photoUrl ?: author.photoUrl, author.name, modifier.size(88.dp)) }
    val name = @Composable {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(author.name, Modifier.semantics { heading() }, style = Theme.display(30, most = 1.5f))
            AuthorPage.life(known?.years ?: author.years)?.let { Hint(it) }
        }
    }
    Column {
        if (banner.isNotEmpty()) Band(banner)
        Column(Modifier.padding(start = 20.dp, end = 20.dp, bottom = 20.dp, top = if (banner.isEmpty()) 20.dp else 0.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            when {
                banner.isNotEmpty() -> {
                    photo(Modifier.layout { part, room ->
                        val placed = part.measure(room)
                        val up = 44.dp.roundToPx()
                        layout(placed.width, placed.height - up) { placed.place(0, -up) }
                    })
                    name()
                }
                Theme.largeText -> {
                    photo(Modifier)
                    name()
                }
                else -> Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    photo(Modifier)
                    name()
                }
            }
            state.answer?.bio?.takeIf { it.isNotBlank() }?.let { Bio(it, key, say) }
            Numbers(state.space.numbers)
            FlowRow(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                val on = state.favorite == true
                SmallPill("Favorite", { favorite(!on) }, icon = if (on) R.drawable.heart_filled else R.drawable.heart, enabled = state.favorite != null && !state.saving, on = on)
                SmallPill("Share", { if (!context.shareWords(WebLinks.author(author.name, key))) say(NO_SHARING) }, icon = R.drawable.share)
            }
        }
    }
}

/** So many covers reach across the widest band. */
private const val WIDEST = 9

/** Their covers as one picture, going over into the card at its foot. */
@Composable
private fun Band(tiles: List<AuthorTile>) = Box(Modifier.fillMaxWidth().height(116.dp).clipToBounds().clearAndSetSemantics {}) {
    Row(Modifier.wrapContentWidth(Alignment.Start, unbounded = true).offset(y = (-14).dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        // A few of them come by again where the band is wide.
        for (tile in List(WIDEST) { tiles[it % tiles.size] }) BookCover(tile.title, tile.authors.firstOrNull(), tile.coverUrl, Modifier.width(76.dp))
    }
    val card = Theme.card.surfaceRaised
    Box(Modifier.matchParentSize().background(Brush.verticalGradient(listOf(card.copy(alpha = 0.15f), card.copy(alpha = 0.85f)))))
}

/** Two lines of the bio until More, and where it's from. */
@Composable
private fun Bio(words: String, key: String?, say: (String) -> Unit) {
    var open by rememberSaveable { mutableStateOf(false) }
    val long = words.length > 140
    val context = LocalContext.current
    Column {
        Text(words, maxLines = if (long && !open) 2 else Int.MAX_VALUE, overflow = TextOverflow.Ellipsis, style = Theme.callout)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
            if (long) {
                TextButton(
                    if (open) "Less" else "More", { open = !open }, Modifier.semantics { contentDescription = if (open) "Show less about this author" else "Show more about this author" },
                    color = Theme.colors.accent, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold),
                )
            }
            if ((open || !long) && AuthorSearch.isOpenLibraryKey(key)) {
                LinkText("From ", "Open Library") { if (!context.openLink(WebLinks.openLibraryAuthor(key!!))) say(NO_BROWSER) }
            }
        }
    }
}

/** What you've read of them. A zero is left out. */
@Composable
private fun Numbers(numbers: AuthorNumbers) {
    if (numbers.read == 0 && numbers.average == null) return
    FlowRow(horizontalArrangement = Arrangement.spacedBy(28.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (numbers.read > 0) Number(Words.formatCount(numbers.read), if (numbers.read == 1) "book read" else "books read")
        if (numbers.pages > 0) Number(Words.formatCount(numbers.pages), "pages")
        numbers.average?.let { Number(it.toString(), "your average", stars = true) }
    }
}

@Composable
private fun Number(count: String, label: String, stars: Boolean = false) = Column(Modifier.clearAndSetSemantics { contentDescription = if (stars) "$count stars, $label" else "$count $label" }) {
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(count, style = Theme.display(24))
        if (stars) TextIcon(R.drawable.star_filled, 16.dp, Theme.colors.accent)
    }
    Text(label, color = Theme.colors.inkMuted, style = Theme.footnote)
}

/** The book after the one you're on, in the series you're in the middle of. */
@Composable
private fun UpNextCard(next: UpNext, moves: TileMoves) = GlassPanel(Modifier.fillMaxWidth()) {
    val tile = next.tile
    val cover = @Composable { TileCover(tile, moves, Modifier.width(80.dp)) }
    val words = @Composable { modifier: Modifier ->
        Column(modifier, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Box(Modifier.clearAndSetSemantics { heading(); text = AnnotatedString("Up next") }) { Overline("Up next", Theme.colors.accent) }
            Text(tile.title, style = Theme.display(20))
            Hint(AuthorPage.upNext(next))
            Box(Modifier.padding(top = 10.dp)) {
                if (tile.status != null) {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        TextIcon(R.drawable.bookmark, 16.dp, Theme.colors.ink)
                        Text("In Want to read", style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
                    }
                } else {
                    SmallPill("Want to read", { moves.want(tile) }, says = "Want to read ${tile.title}", enabled = !moves.busy(tile), strong = true)
                }
            }
        }
    }
    if (Theme.largeText) {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            cover()
            words(Modifier)
        }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
            cover()
            words(Modifier.weight(1f))
        }
    }
}

/** A series in order, side by side: yours ticked off, the rest dimmed. A long one opens where you are in it. */
@Composable
private fun SeriesCard(series: AuthorSeries, moves: TileMoves) = TitledCard(series.name, end = { Hint("${series.read} of ${series.total} read") }) {
    val place = AuthorPage.placeInSeries(series)
    val row = rememberLazyListState(place)
    val before = with(LocalDensity.current) { 32.dp.roundToPx() }
    var stood by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(place, series.tiles.size) {
        // It stays where you left it when you come back to the page.
        val here = "$place ${series.tiles.size}"
        if (stood == here) return@LaunchedEffect
        stood = here
        row.scrollToItem(place, if (place > 0) -before else 0)
    }
    LazyRow(Modifier.bleeds(20.dp), row, PaddingValues(start = 20.dp, end = 20.dp, bottom = 6.dp), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        items(series.tiles, { it.key }) { tile ->
            Column(Modifier.width(coverWidth()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                TileCover(tile, moves, dimmed = tile.status == null)
                Text(AuthorPage.tileLabel(tile), Modifier.clearAndSetSemantics { text = AnnotatedString(AuthorPage.tileLabel(tile)) }, color = Theme.colors.inkMuted, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
            }
        }
    }
}

/** Which friends read this author, and what they liked best. */
@Composable
private fun FriendsCard(friends: AuthorAnswer.Friends) = GlassPanel(Modifier.fillMaxWidth()) {
    val faces = @Composable {
        Row(horizontalArrangement = Arrangement.spacedBy((-8).dp)) { for (one in friends.people) Avatar(one.avatarUrl, one.name, Modifier.size(32.dp)) }
    }
    if (Theme.largeText) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            faces()
            Text(friends.line, style = Theme.callout)
        }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
            faces()
            Text(friends.line, Modifier.weight(1f), style = Theme.callout)
        }
    }
}

/** How many show before "Show all". One or two more than that are simply shown. */
private const val FIRST = 12

/** The books that aren't part of a series, in the order you pick. */
@Composable
private fun BooksCard(title: String, tiles: List<AuthorTile>, moves: TileMoves) {
    var sort by rememberSaveable { mutableStateOf(AuthorSort.MostRead) }
    var all by rememberSaveable { mutableStateOf(false) }
    val sorted = remember(tiles, sort) { AuthorPage.sorted(tiles, sort) }
    val shown = if (all || sorted.size <= FIRST + 3) sorted else sorted.take(FIRST)
    val order: (@Composable () -> Unit)? = if (tiles.size <= 3) null else ({
        var open by remember { mutableStateOf(false) }
        Box {
            SmallPill(sort.label, { open = true }, after = R.drawable.sort, says = "${sort.label}, change the order")
            ChoiceMenu(open, { open = false }, AuthorSort.entries.map { Choice(it.label, if (it == sort) R.drawable.check else null) { sort = it } })
        }
    })
    TitledCard(title, end = order) {
        CoverGrid(shown, coverWidth(), { it.key }) { BookTile(it, moves) }
        if (shown.size < sorted.size) Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { SmallPill("Show all ${sorted.size}", { all = true }) }
    }
}

/** A book that stands alone: its cover, its title, and your stars or the year it came out. */
@Composable
private fun BookTile(tile: AuthorTile, moves: TileMoves) = Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
    Box {
        TileCover(tile, moves)
        if (tile.status == null && tile.candidate != null) {
            CoverPlus("Want to read ${tile.title}", moves.busy(tile), true, { moves.want(tile) }, Modifier.align(Alignment.BottomEnd).offset(12.dp, 12.dp))
        }
    }
    // The cover says the title and whether it's yours.
    Column(Modifier.clearAndSetSemantics {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(tile.title, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote.copy(fontWeight = FontWeight.Medium))
        val rating = tile.rating
        if (rating != null && rating > 0) {
            Stars(rating, size = 12.dp)
        } else {
            val fact = tile.status?.takeIf { it != "finished" }?.let(SearchMatch::statusLabel) ?: tile.year?.toString()
            Text(fact.orEmpty(), color = Theme.colors.inkMuted, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
        }
    }
}

/** A cover that opens its book: ticked once it's read, with a bookmark while it waits in Want to read. */
@Composable
private fun TileCover(tile: AuthorTile, moves: TileMoves, modifier: Modifier = Modifier, dimmed: Boolean = false) = Box(modifier) {
    var menu by remember { mutableStateOf(false) }
    val found = tile.candidate
    Held(moves.copy(tile)) { own ->
        CoverTap(AuthorPage.spoken(tile), { moves.open(tile) }, enabled = !moves.busy(tile), hold = own ?: if (tile.status == null && found != null) Hold("More ways to add") { menu = true } else null) {
            BookCover(tile.title, tile.authors.firstOrNull(), tile.coverUrl, Modifier.fillMaxWidth().alpha(if (dimmed) 0.45f else 1f))
        }
    }
    if (found != null) ChoiceMenu(menu, { menu = false }, addingChoices(found, moves.catalog))
    val mark = when (tile.status) {
        "finished" -> R.drawable.check
        "want_to_read" -> R.drawable.bookmark
        else -> null
    }
    if (mark != null) CoverMark(mark, Modifier.align(Alignment.BottomEnd).offset(6.dp, 6.dp))
}
