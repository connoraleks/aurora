package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.serialization.Serializable
import live.bookworms.app.R
import live.bookworms.app.book.Shops
import live.bookworms.app.book.StoreRow
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Choice
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Lines
import live.bookworms.app.design.Problem
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.keptAsText
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.library.BookExtra
import live.bookworms.app.library.Theirs
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.usage.CountSheet
import live.bookworms.rules.BookGift
import live.bookworms.rules.GiveABook
import live.bookworms.rules.Person
import live.bookworms.rules.Screen
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Words

/** The book that's being given, and the first name of who it's for. */
@Serializable
private data class Giving(val book: SpaceBook, val first: String)

private const val NO_STORES = "Couldn't load the stores"

/**
 * For the books of the one this [model] is about: a book that's also your [own] has the menu of your copy, and one
 * they want to read can be given to them when they're your [friend] and this phone is where the store is. Shows how, over the page.
 */
@Composable
internal fun giveable(model: PersonModel, friend: Person?, own: (bookId: String) -> ShelfRow?): Theirs {
    var giving by rememberSaveable(stateSaver = keptAsText<Giving?>()) { mutableStateOf(null) }
    val gifts = model.gifts
    // Read where a menu draws it, so an answer doesn't draw all of the page again.
    val ways = gifts.ways.collectAsStateWithLifecycle()
    val first = friend?.takeIf { Shops.printBooks() }?.let { Words.firstName(it.displayName) }
    giving?.let { (book, name) -> GiveBookSheet(book, name, ways.value[book.id], { gifts.find(book.id) }) { giving = null } }
    return remember(own, gifts, first) {
        Theirs({ row ->
            if (first == null || !GiveABook.canGive(row.status, row.book.comicKind)) null else BookExtra({ gifts.find(row.bookId) }) {
                val now = ways.value[row.bookId] ?: GiftWays.Asking
                // Always with a note, so what's under it stays where it is.
                Choice("Give to $first", R.drawable.gift, note = now.note, enabled = now is GiftWays.Ready || now == GiftWays.Failed) {
                    gifts.find(row.bookId, again = true)
                    giving = Giving(SpaceBook(row.bookId, row.book.title, row.book.authors, row.coverUrl), first)
                }
            }
        }, own)
    }
}

private val GiftWays.note: String
    get() = when (this) {
        GiftWays.Asking -> "Looking for a print edition"
        GiftWays.None -> "No print edition found"
        GiftWays.Gone -> "Not on their list anymore"
        GiftWays.Failed -> NO_STORES
        is GiftWays.Ready -> gift.choices.first().title
    }

/** The stores that can send a friend a [book] they want to read (GiveBookSheet on the iPhone). */
@Composable
private fun GiveBookSheet(book: SpaceBook, first: String, ways: GiftWays?, find: () -> Unit, close: () -> Unit) {
    CountSheet(Screen.GiveABook)
    // Android closed the app in between.
    LaunchedEffect(ways == null) { if (ways == null) find() }
    AppSheet("Give to $first", close, way = "Close") {
        BesideCover(book, 64.dp) {
            Text(book.title, style = Theme.display(24))
            Text(listOfNotNull(book.authors.firstOrNull(), "$first wants to read this").joinToString(" · "), color = Theme.colors.inkMuted, style = Theme.callout)
        }
        when (ways) {
            is GiftWays.Ready -> GiftCard(ways.gift)
            GiftWays.Failed -> NoGift("$NO_STORES. Check your connection and try again.") { SmallPill("Try again", find) }
            GiftWays.None, GiftWays.Gone -> NoGift("${ways.note}.")
            GiftWays.Asking, null -> WhenSlow { Waiting(GiftWays.Asking.note) }
        }
    }
}

@Composable
private fun NoGift(words: String, then: (@Composable () -> Unit)? = null) = GlassPanel(Modifier.fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(words, color = Theme.colors.inkMuted, style = Theme.callout)
        then?.invoke()
    }
}

@Composable
private fun GiftCard(gift: BookGift) {
    var problem by remember { mutableStateOf<String?>(null) }
    TitledCard("Pick how to give it") {
        Lines(gift.choices, { it.id }) { one ->
            val name = buildAnnotatedString {
                append(one.kind)
                withStyle(SpanStyle(color = Theme.colors.inkMuted, fontWeight = FontWeight.Normal)) { append(if (Theme.largeText) "\n${one.store}" else " · ${one.store}") }
            }
            StoreRow(one.id, one.monogram, name, one.detail, "${one.kind}, ${one.store}. ${one.detail}.", one.url, { problem = it })
        }
        RowDivider()
        SmallPrint(gift.footnote)
    }
    problem?.let { Problem(it) { problem = null } }
}
