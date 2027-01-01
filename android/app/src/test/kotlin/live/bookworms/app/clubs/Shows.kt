package live.bookworms.app.clubs

import live.bookworms.app.data.FakeBackend
import live.bookworms.rules.ClubShowing
import live.bookworms.rules.ClubStage
import live.bookworms.rules.ShownBook
import live.bookworms.rules.SpaceBook

/** The code of a link that shows what a club votes on. */
const val SHARED = "SHARE23456"

val SHOWN = listOf(
    ShownBook(SpaceBook("salt", "The Salt Road", listOf("Ines Duarte")), "Historical fiction · 342 pages"),
    ShownBook(SpaceBook("owls", "A Parliament of Owls", listOf("Ana Reyes", "Leo Park")), "412 pages"),
    ShownBook(SpaceBook("plain", "Plain Stones"), ""),
)

/** What Tidewater shows who isn't in it. */
fun FakeBackend.withShowing(stage: ClubStage = ClubStage.Voting, books: List<ShownBook> = SHOWN, total: Int = books.size) = apply {
    showings = showings + ("tide" to ClubShowing(stage, "February pick".takeIf { stage != ClubStage.UpNext }, total, books))
}
