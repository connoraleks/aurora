package live.bookworms.app.clubs

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.BookplateView
import live.bookworms.app.design.Theme
import live.bookworms.app.design.color
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ClubLook

/** A club's emblem, or nothing when it has none. [says] is for TalkBack, where no name beside it says whose it is. */
@Composable
internal fun ClubEmblem(look: ClubLook, size: Dp, modifier: Modifier = Modifier, says: String? = null) {
    val emblem = look.emblem ?: return
    Box(modifier.clearAndSetSemantics {
        if (says == null) return@clearAndSetSemantics
        contentDescription = says
        role = Role.Image
    }) { BookplateView(emblem, Modifier.size(size), decorative = true) }
}

/** Its motto, printed as its emblem is. */
@Composable
internal fun ClubMotto(look: ClubLook, modifier: Modifier = Modifier) {
    if (look.motto.isEmpty()) return
    Text(
        look.motto, modifier.background(color(Bookplate.PAPER), RoundedCornerShape(16.dp)).padding(horizontal = 14.dp, vertical = 5.dp).semantics { contentDescription = "Motto: ${look.motto}" },
        color = color(look.ink.color), style = Theme.display(15).copy(fontStyle = FontStyle.Italic),
    )
}
