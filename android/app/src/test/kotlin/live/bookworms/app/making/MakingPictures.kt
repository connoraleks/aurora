package live.bookworms.app.making

import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasText
import java.time.LocalDate
import kotlinx.coroutines.flow.MutableStateFlow
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.Look
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.MyPage
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.AppThemeStore
import live.bookworms.app.design.Theme
import live.bookworms.app.design.picture
import live.bookworms.app.finish.FinishStyle
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.PageParts
import live.bookworms.app.friends.YourPage
import live.bookworms.app.friends.withPeople
import live.bookworms.app.home.HomeCards
import live.bookworms.app.library.LibraryModel
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfLooks
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.TagStore
import live.bookworms.app.library.row
import live.bookworms.app.search.SearchModel
import live.bookworms.app.settings.MyPicture
import live.bookworms.app.settings.PictureChooser
import live.bookworms.app.theme.ThemeModel
import live.bookworms.rules.Keepsake
import live.bookworms.rules.MakeItYoursStep
import live.bookworms.rules.Mode
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.SpaceBook
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** The six steps of Make it yours. */
@RunWith(RobolectricTestRunner::class)
class MakingPictures {
    private val titles = listOf("The Salt Road", "Low Tide", "The Copper Orchard", "Night Boats", "Emma")
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withPeople().apply {
        books = titles.mapIndexed { i, title -> row(title, author = "Ines Duarte", updated = "2026-12-2${9 - i}T10:00:00Z") }
        profile = profile.copy(genres = listOf("Fantasy", "Science fiction"))
        myPage = MyPage(top = titles.take(3).map { SpaceBook("book-$it", it, listOf("Ines Duarte")) })
        earned = Keepsake.entries.take(3)
        built = ShelfLook(ShelfStyle.Walnut, keepsakes = Keepsake.entries.take(1))
    }

    private fun step(name: String, first: MakeItYoursStep, byItself: Boolean = false, until: SemanticsMatcher = hasText(first.title)) {
        val copies = copiesHere()
        val notes = Notes()
        val shelf = ShelfModel(service, copies, ME)
        val picture = MyPicture(service, { byteArrayOf(1) }, { byteArrayOf(2) }) { _, _ -> }
        val dress = ThemeModel(service, AppThemeStore(service, copies), ME, notes)
        val looks = ShelfLooks(service, copies, ME, notes)
        val your = YourPage(service, notes, picture) { NOON }
        val page = PageParts(your, dress, looks, shelf, MyShelves(service, shelf.books, { shelf.refresh() }, copies, ME, notes), SearchModel(service, copies, ME), service::addToCatalog, notes) { NOON }
        val parts = MakingParts(
            page, LibraryModel(service, shelf, TagStore(service, copies, ME), MutableStateFlow(null), MutableStateFlow(null), copies, ME), HomeCards(service, copies, ME, notes), FinishStyle(service, copies, ME, notes),
            PictureChooser(ME, notes, { null }, picture), MutableStateFlow(Me("Sam Reed", "sam")),
        ) { LocalDate.parse("2026-12-31") }
        val making = MakeItYours(your, dress, looks)
        picture("making-$name", until = until) {
            // It wears what your account says.
            service.look = Look(if (Theme.card.mode == Mode.Night) "night" else "paper")
            LaunchedEffect(Unit) { shelf.refresh() }
            MakeItYoursSheet(making, parts, byItself, first) {}
        }
    }

    @Test fun `what you like to read, when it opens by itself`() = step("genres", MakeItYoursStep.Genres, byItself = true)
    @Test fun `your favorite books`() = step("books", MakeItYoursStep.Books)
    @Test fun `a theme`() = step("theme", MakeItYoursStep.Theme)
    @Test fun `your picture`() = step("picture", MakeItYoursStep.Picture)
    @Test fun `your bookcase`() = step("bookcase", MakeItYoursStep.Bookcase)
    @Test fun `the rest`() = step("more", MakeItYoursStep.More)
}
