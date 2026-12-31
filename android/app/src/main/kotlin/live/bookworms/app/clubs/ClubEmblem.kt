package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.unit.Dp
import live.bookworms.app.design.BookplateView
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
