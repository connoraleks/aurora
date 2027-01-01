package live.bookworms.app.clubs

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import live.bookworms.app.data.ClubMember
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Theme
import live.bookworms.rules.Race
import live.bookworms.rules.Words

/** How wide a face on it is, its ring included. */
private val FaceSize = 32.dp

/**
 * Where everyone is in the club's book, on one line that's [filled] up to you (RaceTrack on the
 * iPhone). No face covers another: those close together stand side by side. It's one thing to
 * TalkBack, which hears what it [says].
 */
@Composable
internal fun RaceLine(rows: List<Race.Row>, me: String?, says: String, face: @Composable (userId: String) -> Unit, modifier: Modifier = Modifier, filled: Boolean = true) =
    BoxWithConstraints(modifier.fillMaxWidth().height(44.dp).clearAndSetSemantics { contentDescription = says }, contentAlignment = Alignment.CenterStart) {
        val spots = Race.spots(rows, me)
        val room = (maxWidth - FaceSize).coerceAtLeast(1.dp)
        val places = Race.places(spots, room.value.toDouble(), FaceSize.value + 2.0)
        val mine = spots.find { it.userIds.first() == me }?.position ?: 0.0
        Box(Modifier.fillMaxWidth().height(5.dp).background(Theme.colors.surfaceSunken, CircleShape))
        if (filled && mine > 0) Box(Modifier.width(FaceSize / 2 + room * (mine / 100).toFloat()).height(5.dp).background(Theme.colors.accent, CircleShape))
        spots.forEachIndexed { i, spot ->
            val id = spot.userIds.first()
            // The color behind a letter is see-through, and the line would show in it.
            Box(Modifier.offset(x = places[i].dp).zIndex(if (id == me) 101f else spot.position.toFloat()).size(FaceSize).background(Theme.colors.bg, CircleShape)) {
                if (spot.userIds.size > 1) More(spot.userIds.size) else face(id)
            }
        }
    }

/** "🏃 Ana and 2 others passed you this week.", if anybody did. */
@Composable
internal fun PassedYou(rows: List<Race.Row>, me: String?, name: (userId: String) -> String?) {
    val passed = Race.passedYou(rows, me)
    val first = passed.firstOrNull()?.let { name(it)?.let(Words::firstName) ?: "Someone" } ?: return
    Text("🏃 ${if (passed.size == 1) first else "$first and ${Words.counted(passed.size - 1, "other")}"} passed you this week.", color = Theme.colors.inkMuted, style = Theme.footnote)
}

@Composable
private fun More(count: Int) = Box(Modifier.size(FaceSize).background(Theme.colors.surfaceRaised, CircleShape).border(1.dp, Theme.colors.lineStrong, CircleShape), Alignment.Center) {
    // As large as its circle, whatever the phone's text is.
    val size = with(LocalDensity.current) { 12.dp.toSp() }
    Text("+${Words.formatCount(count)}", color = Theme.colors.ink, maxLines = 1, softWrap = false, style = Theme.footnote.copy(fontSize = size, lineHeight = size, fontWeight = FontWeight.SemiBold))
}

/** Somebody's face in its ring, which is stronger around yours. */
@Composable
internal fun RacingFace(member: ClubMember?, yours: Boolean) = RacingFace(member?.person?.avatarUrl, member?.name ?: "?", yours)

@Composable
internal fun RacingFace(picture: String?, name: String, yours: Boolean) =
    Box(Modifier.size(FaceSize).border(if (yours) 2.dp else 1.dp, if (yours) Theme.colors.accent else Theme.colors.lineStrong, CircleShape).padding(2.dp)) { Avatar(picture, name) }
