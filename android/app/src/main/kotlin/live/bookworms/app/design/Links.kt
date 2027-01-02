package live.bookworms.app.design

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.provider.CalendarContract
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
import java.time.Instant

/** Opens a page in the browser, or in the app that's there for it. False when the phone has neither. */
fun Context.openLink(address: String): Boolean = start(Intent(Intent.ACTION_VIEW, address.toUri()).addCategory(Intent.CATEGORY_BROWSABLE))

/** The same, but never in this app, whose own address it may be: what's looked for is anything that opens web pages. */
fun Context.openInBrowser(address: Uri): Boolean = start(
    Intent(Intent.ACTION_VIEW, address).addCategory(Intent.CATEGORY_BROWSABLE).apply { selector = Intent(Intent.ACTION_VIEW, Uri.fromParts("https", "", null)).addCategory(Intent.CATEGORY_BROWSABLE) },
)

/** What Android lets this app show, and its list of the kinds. */
fun Context.openAlertSettings(): Boolean = start(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName))

/** Starts an email to [address] in whatever you write yours with. False when there's nothing to. */
fun Context.writeTo(address: String): Boolean = start(Intent(Intent.ACTION_SENDTO, "mailto:$address".toUri()))

/** Where readers write when something's wrong. */
const val SUPPORT = "support@bookworms.live"

/** The calendar's own page for something new, with this filled in. What comes of it is between you and your calendar. False when there is none. */
fun Context.addToCalendar(title: String, start: Instant, end: Instant, place: String?, notes: String?): Boolean = start(
    Intent(Intent.ACTION_INSERT, CalendarContract.Events.CONTENT_URI).putExtra(CalendarContract.Events.TITLE, title)
        .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, start.toEpochMilli()).putExtra(CalendarContract.EXTRA_EVENT_END_TIME, end.toEpochMilli())
        .putExtra(CalendarContract.Events.EVENT_LOCATION, place).putExtra(CalendarContract.Events.DESCRIPTION, notes),
)

/** For when it couldn't. */
const val NO_CALENDAR = "There's no calendar app here to add it to."

/** Android's own sheet to send [words] with. */
fun Context.shareWords(words: String): Boolean = start(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, words), null))

/** The same for a picture, with a [link] people can tap. The app you pick may read this one file ([address]), and nothing else. */
fun Context.sharePicture(address: Uri, link: String?, title: String): Boolean = start(
    Intent.createChooser(
        Intent(Intent.ACTION_SEND).setType(PNG).putExtra(Intent.EXTRA_STREAM, address).putExtra(Intent.EXTRA_TEXT, link).putExtra(Intent.EXTRA_TITLE, title)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION).apply { clipData = picture(address) },
        null,
    ),
)

/** Puts the picture itself where it can be pasted, see-through parts and all. */
fun Context.copyPicture(address: Uri) = getSystemService(ClipboardManager::class.java).setPrimaryClip(picture(address))

private const val PNG = "image/png"

private fun picture(address: Uri) = ClipData(null, arrayOf(PNG), ClipData.Item(address))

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
