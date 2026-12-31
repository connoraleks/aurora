package live.bookworms.app.share

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.design.NO_SHARING
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.Theme
import live.bookworms.app.design.shareWords
import live.bookworms.rules.CardSide
import live.bookworms.rules.Mode
import live.bookworms.rules.PictureLook
import live.bookworms.rules.WebLinks

/**
 * Your library card as a picture (LibraryCardSheet on the iPhone): the front with your page on it, the back with
 * your latest finishes, and your page's link alone. It names you until you switch that off. It opens in Night or
 * Paper, whichever the app is in, and [more] stands under it.
 */
@Composable
internal fun LibraryCardSheet(username: String, studio: PictureStudio, more: @Composable () -> Unit = {}, close: () -> Unit) {
    var side by rememberSaveable { mutableStateOf(CardSide.Front) }
    var named by rememberSaveable { mutableStateOf(true) }
    SharePictureSheet(
        side.moment(username, named), studio, CardSide.TITLE,
        options = {
            Segments(CardSide.NAME, CardSide.entries, side, { it.label }) { side = it }
            SwitchRow(CardSide.NAMED, null, named, { named = it })
        },
        start = if (Theme.card.mode == Mode.Paper) PictureLook.Paper else PictureLook.Night,
        below = {
            more()
            PlainLink(CardSide.LINK_PROMPT, CardSide.LINK, WebLinks.person(username))
        },
        close = close,
    )
}

/** Sends the [address] without the picture. It's there too when the picture can't be drawn. */
@Composable
internal fun PlainLink(prompt: String, label: String, address: String) = Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) {
    val context = LocalContext.current
    var nobody by remember { mutableStateOf(false) }
    Text(prompt, color = Theme.colors.inkMuted, style = Theme.callout)
    PillButton(label, { nobody = !context.shareWords(address) }, Modifier.fillMaxWidth(), PillKind.Secondary, icon = { ButtonIcon(R.drawable.link, PillKind.Secondary) })
    if (nobody) Why(NO_SHARING)
}
