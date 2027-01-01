package live.bookworms.app.clubs

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.font.FontWeight
import androidx.lifecycle.viewmodel.compose.viewModel
import live.bookworms.app.book.CoverModel
import live.bookworms.app.book.Editions
import live.bookworms.app.data.Talk
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Hint
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme

/** Chooses the edition whose cover the club called [name] shows for its book. [pick] gets it, or null to follow the owner's, and the sheet goes at once. */
@Composable
internal fun ClubCoverSheet(talk: Talk, name: String, model: DiscussionModel, pick: (coverUrl: String?) -> Unit, close: () -> Unit) {
    val covers = viewModel(key = "club covers of ${talk.clubBookId}") { CoverModel(model::covers) }
    LaunchedEffect(covers) { covers.load() }
    var picked by remember { mutableStateOf(false) }
    val take = { coverUrl: String? ->
        picked = true
        pick(coverUrl)
    }
    val gone = {
        covers.left()
        close()
    }
    AppSheet("Club cover art", gone, done = picked, full = true) {
        Hint("What $name shows for ${talk.book.title}. It follows the owner's cover art until you pick one.")
        TextButton("Follow the owner's cover art", { take(null) }, enabled = !picked, color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        Editions(covers, talk.book.title, talk.book.authors.firstOrNull(), { it.coverUrl == talk.book.coverUrl }, !picked, take)
    }
}
