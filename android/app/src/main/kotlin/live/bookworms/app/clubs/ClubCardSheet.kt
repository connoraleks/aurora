package live.bookworms.app.clubs

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.design.Beside
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.share.SharePictureSheet
import live.bookworms.rules.Mode
import live.bookworms.rules.Moment
import live.bookworms.rules.PictureLook

/** A club's card as a picture (ClubCardSheet on the iPhone): its emblem, what it has read and covers it has in common. It names nobody and carries no link. Who runs the club can go on to [invite] somebody. */
@Composable
internal fun ClubCardSheet(model: ClubModel, studio: PictureStudio, invite: (clubId: String) -> Unit, close: () -> Unit) {
    val known by model.page.collectAsStateWithLifecycle()
    val out = {
        studio.done()
        close()
    }
    // It isn't known yet when Android closed the app under this.
    val club = known.club ?: return LaunchedEffect(known.gone) { if (known.gone) out() else model.load() }
    SharePictureSheet(
        Moment.ClubCard(club.id, club.name), studio, TITLE,
        start = if (Theme.card.mode == Mode.Paper) PictureLook.Paper else PictureLook.Night,
        below = if (club.role.isAdmin) ({
            Beside(Modifier.fillMaxWidth()) {
                Text("Want someone to join?", color = Theme.colors.inkMuted, style = Theme.callout)
                SmallPill("Invite people", {
                    out()
                    invite(club.id)
                })
            }
        }) else null,
        close = close,
    )
}

internal const val TITLE = "Club card"
