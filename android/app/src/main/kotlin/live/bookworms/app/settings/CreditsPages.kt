package live.bookworms.app.settings

import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import live.bookworms.app.BuildConfig
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.LinkText
import live.bookworms.app.design.NO_BROWSER
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Theme
import live.bookworms.app.design.openLink
import live.bookworms.app.shell.NoticeKey
import live.bookworms.app.shell.SubPage

/** Where what's known of your books comes from (src/domain/site.ts). */
private val SOURCES = listOf(
    "Open Library" to "https://openlibrary.org",
    "Google Books" to "https://books.google.com",
    "Hardcover" to "https://hardcover.app",
    "Metron" to "https://metron.cloud",
    "Grand Comics Database" to "https://www.comics.org",
    "Audnexus" to "https://audnex.us",
)

@Composable
internal fun CreditsPage(say: (String) -> Unit, back: () -> Unit) = SubPage(back, "Book data") {
    val app = LocalContext.current
    GlassPanel {
        Column {
            for ((name, address) in SOURCES) {
                if (name != SOURCES.first().first) RowDivider(Modifier.padding(vertical = 4.dp))
                ActionRow(null, name, lead = false) { if (!app.openLink(address)) say(NO_BROWSER) }
            }
        }
    }
    Text(
        "Book Worms doesn't have its own catalog. Book details, covers, comic issues and audiobook chapter times come from these services. Covers and descriptions belong to their publishers and authors. Lists of the issues a collected edition reprints come from the Grand Comics Database under CC BY-SA 4.0.",
        color = Theme.colors.inkMuted, style = Theme.footnote,
    )
}

/** Other people's software, fonts and drawings in the app, which `npm run notices:android` writes down. */
@Serializable
internal class Notices(val libraries: List<Notice>, val fonts: List<Notice>, private val texts: List<String>) {
    /** Its [modules] and [files] are what of the app is its. */
    @Serializable
    class Notice(val name: String, val license: String, val url: String, val texts: List<Int>, val modules: List<String> = emptyList(), val files: List<String> = emptyList())

    /** What a [notice] asks to be shown, word for word from its project. */
    fun text(notice: Notice) = notice.texts.joinToString("\n\n") { texts[it] }

    companion object {
        /** Once read, so that the list stands at once when you come back to it, and where you left it. */
        @Volatile var kept: Notices? = null
            private set

        fun of(context: Context): Notices = kept ?: context.assets.open("acknowledgements.json").use { Json.decodeFromString<Notices>(it.readBytes().decodeToString()) }.also { kept = it }
    }
}

@Composable
private fun notices(): Notices? {
    val app = LocalContext.current.applicationContext
    val read by produceState(Notices.kept) { if (value == null) value = withContext(Dispatchers.IO) { Notices.of(app) } }
    return read
}

/** Whose work is in the app (AcknowledgementsView on the iPhone). */
@Composable
internal fun AcknowledgementsPage(say: (String) -> Unit, open: (NoticeKey) -> Unit, back: () -> Unit) = SubPage(back, "Acknowledgements") {
    val app = LocalContext.current
    val all = notices() ?: return@SubPage
    @Composable fun row(notice: Notices.Notice): @Composable () -> Unit = {
        ActionRow(null, notice.name, notice.license) { open(NoticeKey(notice.name)) }
    }
    SettingsCard("Libraries", *all.libraries.map { row(it) }.toTypedArray(), note = "Book Worms is built with open-source software that other people made and shared. Tap one to read its license.")
    SettingsCard("Fonts, drawings and definitions", *all.fonts.map { row(it) }.toTypedArray())
    GlassPanel { ActionRow(null, "Libraries the website uses", lead = false) { if (!app.openLink("${BuildConfig.WEBSITE}/acknowledgements")) say(NO_BROWSER) } }
}

/** One license, in full. */
@Composable
internal fun NoticePage(name: String, say: (String) -> Unit, back: () -> Unit) = SubPage(back, name) {
    val app = LocalContext.current
    val all = notices() ?: return@SubPage
    val notice = (all.libraries + all.fonts).find { it.name == name } ?: return@SubPage
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(notice.license, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        LinkText("", "Project page", Theme.callout) { if (!app.openLink(notice.url)) say(NO_BROWSER) }
    }
    SelectionContainer { Text(all.text(notice), color = Theme.colors.inkMuted, style = Theme.footnote) }
}
