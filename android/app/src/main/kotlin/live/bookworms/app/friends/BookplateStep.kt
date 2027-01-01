package live.bookworms.app.friends

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.design.PlateEditor

/** Makes, changes or removes your bookplate (BookplateEditorSection on the iPhone). */
@Composable
internal fun BookplateStep(parts: PageParts, close: () -> Unit) {
    val more by parts.your.pictureWaits.collectAsStateWithLifecycle()
    StepSheet(PageStep.Bookplate, parts.your, parts.notes, close, unfit = { it.bookplate?.problem != null }, more = more, send = parts.your::saveBookplate) { page ->
        PlateEditor(
            page.now.bookplate, page.now.name, "A little emblem of your own. It signs your guestbook notes and stamps the pictures you share, like your library card. To use it as your picture too, choose Change picture in Settings.",
            "Make a bookplate", "Remove bookplate", page.wrong, page.still,
        ) { change -> page.change { it.copy(bookplate = change(it.bookplate)) } }
    }
}
