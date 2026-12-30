package live.bookworms.app.design

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri

/** Opens a page in the browser, or in the app that's there for it. False when the phone has neither. */
fun Context.openLink(address: String): Boolean = start(Intent(Intent.ACTION_VIEW, address.toUri()).addCategory(Intent.CATEGORY_BROWSABLE))

/** Android's own sheet to send [words] with. */
fun Context.shareWords(words: String): Boolean = start(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, words), null))

/** What's said when there isn't. */
const val NO_SHARING = "There's no app here to share it with."

/** Puts [words] where they can be pasted. */
fun Context.copyWords(words: String) = getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText(null, words))

private fun Context.start(intent: Intent): Boolean = try {
    startActivity(intent)
    true
} catch (_: ActivityNotFoundException) {
    false
}

/** For when [openLink] couldn't. */
const val NO_BROWSER = "There's no browser here to open it with."

/** A quiet line whose [link] part leads out of the app. */
@Composable
fun LinkText(before: String, link: String, style: TextStyle = Theme.footnote, onClick: () -> Unit) = Box(
    Modifier.clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button, onClick = onClick).defaultMinSize(48.dp, 48.dp), contentAlignment = Alignment.CenterStart,
) {
    Text(
        buildAnnotatedString {
            append(before)
            withStyle(SpanStyle(textDecoration = TextDecoration.Underline)) { append(link) }
        },
        color = Theme.colors.inkMuted, style = style,
    )
}
