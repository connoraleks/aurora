package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.maxLengthTrim
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.R
import live.bookworms.app.book.Heading
import live.bookworms.app.data.MyPage
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.settings.AddField
import live.bookworms.app.settings.GenreChoices
import live.bookworms.rules.FavoriteGenres
import live.bookworms.rules.Favorites
import live.bookworms.rules.ProfileShowcase


private val Most = InputTransformation.maxLengthTrim(ProfileShowcase.LONGEST_NAME)

/** The authors, series and genres you love (FavoriteNamesEditor on the iPhone). A name you typed counts, added or not. */
@Composable
internal fun FavoritesStep(parts: PageParts, close: () -> Unit) {
    val author = rememberTextFieldState()
    val series = rememberTextFieldState()
    val genre = rememberTextFieldState()
    fun finish(page: MyPage) = page.copy(favorites = Favorites(page.favorites.authors + "${author.text}", page.favorites.series + "${series.text}"), genres = page.genres + "${genre.text}")
    StepSheet(PageStep.Favorites, parts.your, parts.notes, close, finish = ::finish) { page ->
        val books by parts.shelf.books.collectAsStateWithLifecycle()
        val favorites = page.now.favorites
        val authors = remember(books, favorites.authors) { ProfileShowcase.suggested(books.orEmpty().flatMap { it.book.authors }, favorites.authors) }
        val stories = remember(books, favorites.series) { ProfileShowcase.suggested(books.orEmpty().mapNotNull { it.ownSeriesName ?: it.book.seriesName }, favorites.series) }
        Names("Favorite authors", "Add an author", "Up to 5. Anyone who can see your profile sees your favorites, like your bio.", favorites.authors, authors, author, page) { all -> page.change { it.copy(favorites = it.favorites.copy(authors = all)) } }
        Names("Favorite series", "Add a series", "Up to 5.", favorites.series, stories, series, page) { all -> page.change { it.copy(favorites = it.favorites.copy(series = all)) } }
        FormPart(wrong = page.wrong) {
            Heading("Favorite genres")
            GenreChoices(
                page.now.genres, genre, { picked -> page.change { it.copy(genres = FavoriteGenres.picking(it.genres, picked)) } },
                { typed -> FavoriteGenres.adding(page.now.genres, typed)?.let { all -> page.change { it.copy(genres = all) } } != null }, page.still,
            )
        }
    }
}

/** Some [names], what your library [offers] beside them, and what you're [typing]. */
@Composable
private fun Names(title: String, add: String, note: String, names: List<String>, offers: List<String>, typing: TextFieldState, page: Changing, change: (List<String>) -> Unit) {
    val full = names.size >= ProfileShowcase.MOST_FAVORITES
    FormPart(if (full) "That's all five. Remove one to add another." else note) {
        Heading(title)
        if (names.isNotEmpty()) {
            GlassPanel(Modifier.fillMaxWidth(), padding = 0.dp) {
                Column {
                    names.forEachIndexed { i, name ->
                        if (i > 0) RowDivider(Modifier.padding(horizontal = 16.dp))
                        Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(name, Modifier.weight(1f).padding(vertical = 12.dp))
                            TakeOff("Remove $name", page.still) { change(names - name) }
                        }
                    }
                }
            }
        }
        if (!full) {
            AddField(add, typing, KeyboardCapitalization.Words, page.still, typed = Most) { typed ->
                val all = ProfileShowcase.cleanNames(names + typed)
                if (all != names) change(all)
                typed.isNotBlank()
            }
            if (offers.isNotEmpty()) {
                Text("From your library", color = Theme.colors.inkMuted, style = Theme.footnote)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    for (name in offers) SmallPill(name, { change(ProfileShowcase.cleanNames(names + name)) }, icon = R.drawable.plus, says = "$name, add", enabled = page.still)
                }
            }
        }
    }
}
