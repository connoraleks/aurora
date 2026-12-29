package live.bookworms.app.importing

import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.jan.supabase.postgrest.from
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.time.ZoneId
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import live.bookworms.app.R
import live.bookworms.app.data.ImportCount
import live.bookworms.app.data.ImportSource
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.NO_BROWSER
import live.bookworms.app.design.Overline
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Problem
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.Question
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.openLink
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.library.reading
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.Days
import live.bookworms.rules.Words

/**
 * Brings your books in from the file Goodreads, StoryGraph, Hardcover or Amazon gives
 * (ImportBooksView on the iPhone). It can be left while it works.
 */
@Composable
fun ImportPage(model: ImportModel, back: () -> Unit) {
    val now by model.state.collectAsStateWithLifecycle()
    var undoing by rememberSaveable { mutableStateOf<String?>(null) }
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(model) { model.look() }
    DisposableEffect(model) {
        model.watched(true)
        onDispose { model.watched(false) }
    }
    val running = now.stage is ImportStage.Running
    val view = LocalView.current
    DisposableEffect(running) {
        view.keepScreenOn = running
        onDispose { view.keepScreenOn = false }
    }
    SubPage(back, "Import books", width = 700.dp) {
        Hint("Bring your reading history with you. Books you already have here stay as they are; imports only fill in what's missing.")
        if (now.overview.checks.isNotEmpty()) Checks(now, model::resolve)
        GlassPanel(Modifier.fillMaxWidth()) {
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Overline("From Goodreads, StoryGraph, Hardcover or Audible", Theme.colors.accent)
                when (val stage = now.stage) {
                    ImportStage.Pick -> Pick(now.from, model) { problem = it }
                    ImportStage.Reading -> Row(Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }, horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                        CircularProgressIndicator(Modifier.size(22.dp).clearAndSetSemantics {}, color = Theme.colors.inkMuted, strokeWidth = 2.5.dp)
                        Hint("Reading your export…")
                    }
                    is ImportStage.Ready -> Ready(stage, now, model)
                    is ImportStage.Running -> {
                        Strong("Importing ${Words.formatCount(stage.done)} of ${Words.formatCount(stage.total)}…")
                        ProgressLine(100.0 * stage.done / maxOf(1, stage.total), Modifier.clearAndSetSemantics {}, height = 6.dp)
                        SmallPrint("${soFar(stage.count)} Keep the app open until it's done.")
                    }
                    is ImportStage.Stopped -> {
                        Strong("Stopped at ${Words.formatCount(stage.done)} of ${Words.formatCount(stage.total)}")
                        Hint("${soFar(stage.count)} Couldn't reach Book Worms. Check your connection, then go on with the rest.")
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            PillButton("Go on", model::goOn)
                            PillButton("Stop here", model::end, kind = PillKind.Secondary)
                        }
                    }
                    is ImportStage.Done -> {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                            TextIcon(R.drawable.check, 20.dp, Theme.colors.accent)
                            Strong("Import finished")
                        }
                        Hint(ImportWords.done(stage.count))
                        PillButton("Import another file", model::again, kind = PillKind.Secondary)
                    }
                }
            }
        }
        if (now.overview.imports.isNotEmpty()) History(now, running) { undoing = it }
    }
    undoing?.let { id ->
        Question(
            "Undo this import?", "Undo import", { model.undo(id) },
            message = "Books it added leave your library, unless you've logged progress on them since. Books you already had keep what it filled in.",
        ) { undoing = null }
    }
    (now.wrong ?: problem)?.let {
        Problem(it) {
            model.heard()
            problem = null
        }
    }
}

private fun soFar(count: ImportCount) = "${Words.formatCount(count.added)} added, ${Words.formatCount(count.merged)} already here."

@Composable
private fun Strong(words: String) = Text(words, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.ink, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))

/** How to get the file, and the way to choose it. */
@Composable
private fun Pick(from: ImportSource, model: ImportModel, say: (String) -> Unit) {
    val context = LocalContext.current
    val files = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { file ->
        if (file != null) {
            val phone = context.applicationContext.contentResolver
            model.read(phone.nameOf(file)) { phone.bytesOf(file) }
        }
    }
    Segments("Where your books are now", ImportSource.entries, from, ImportSource::label, pick = model::from)
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        ImportWords.steps(from).forEachIndexed { i, step ->
            Row(Modifier.semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("${i + 1}", Modifier.widthIn(min = 16.dp), color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.Bold))
                Hint(step)
            }
        }
    }
    CardAction(ImportWords.siteLabel(from)) { if (!context.openLink(ImportWords.site(from))) say(NO_BROWSER) }
    SmallPrint(ImportWords.note(from))
    // Every phone has its own idea of what a CSV is called, so any file can be tapped. The website says what it is.
    PillButton("Choose ${from.label} file", {
        try {
            files.launch(arrayOf("*/*"))
        } catch (_: ActivityNotFoundException) {
            say("This phone has no app to choose a file with.")
        }
    }, Modifier.fillMaxWidth())
}

private fun ContentResolver.nameOf(file: Uri): String = try {
    query(file, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
} catch (_: RuntimeException) {
    null // Its app is what answers here, and may throw anything.
} ?: file.lastPathSegment?.substringAfterLast('/') ?: "export"

/** One byte more than the website takes, at most, so a film chosen by mistake doesn't fill the phone's memory. */
private suspend fun ContentResolver.bytesOf(file: Uri): ByteArray? = withContext(Dispatchers.IO) {
    try {
        openInputStream(file)?.use { it.readAtMost(ImportModel.MOST + 1) }
    } catch (_: IOException) {
        null
    } catch (_: RuntimeException) {
        null
    }
}

private fun InputStream.readAtMost(most: Int): ByteArray {
    val out = ByteArrayOutputStream()
    val part = ByteArray(64 * 1024)
    while (out.size() < most) {
        val n = read(part, 0, minOf(part.size, most - out.size()))
        if (n < 0) break
        out.write(part, 0, n)
    }
    return out.toByteArray()
}

/** What's in the file, and what of it goes. */
@Composable
private fun Ready(stage: ImportStage.Ready, now: ImportNow, model: ImportModel) {
    val (export, fileName) = stage
    val sum = export.summary
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Strong("${Words.counted(sum.total, "book")} in your ${export.source.label} export")
        SmallPrint(fileName)
    }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Line(sum.finished, "read")
        Line(sum.reading, "reading now")
        Line(sum.wantToRead, "want to read")
        Line(sum.didNotFinish, "did not finish")
        Line(sum.shelves, if (sum.shelves == 1) "custom shelf" else "custom shelves")
        Line(export.skipped, "${if (export.skipped == 1) "row" else "rows"} with nothing to import (skipped)")
    }
    if (sum.wantToRead > 0 || sum.reviews > 0) Column {
        val wanted = Words.formatCount(sum.wantToRead)
        if (sum.wantToRead > 0) SwitchRow(if (export.source == ImportSource.Audible) "Import books I haven't started ($wanted)" else "Import my want-to-read list ($wanted)", null, now.wantToRead, model::wantToRead)
        if (sum.reviews > 0) SwitchRow("Import my reviews (${Words.formatCount(sum.reviews)})", null, now.reviews, model::reviews)
    }
    SmallPrint("Finished dates come along, so books finished this year count toward your goal. Imports don't post to your friends' feeds.")
    val count = remember(export, now.wantToRead) { export.sent(now.wantToRead).size }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PillButton("Import ${Words.counted(count, "book")}", model::start, enabled = count > 0)
        PillButton("Cancel", model::again, kind = PillKind.Secondary)
    }
}

@Composable
private fun Line(count: Int, what: String) {
    if (count > 0) Text(buildAnnotatedString {
        withStyle(SpanStyle(Theme.colors.ink, fontWeight = FontWeight.SemiBold)) { append(Words.formatCount(count)) }
        append(" $what")
    }, color = Theme.colors.inkMuted, style = Theme.callout)
}

/** Books that were matched by title and author alone. */
@Composable
private fun Checks(now: ImportNow, resolve: (id: String, keep: Boolean) -> Unit) = TitledCard("Check these matches") {
    Hint("These were matched by title and author. Keep the match, or use the details from your export.")
    now.overview.checks.forEachIndexed { i, check ->
        if (i > 0) RowDivider()
        key(check.id) {
            val book = check.book
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                Box(Modifier.clearAndSetSemantics {}) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(48.dp), small = true) }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(book.title, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                    val by = listOfNotNull(book.authors.take(2).joinToString().ifEmpty { null }, book.publishedYear?.toString()).joinToString(" · ")
                    if (by.isNotEmpty()) SmallPrint(by)
                    check.original?.title?.takeIf { it != book.title }?.let { SmallPrint("Your export: $it") }
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        SmallPill("Looks right", { resolve(check.id, true) }, enabled = now.checking == null)
                        SmallPill("Wrong book", { resolve(check.id, false) }, enabled = now.checking == null)
                    }
                }
            }
        }
    }
}

@Composable
private fun History(now: ImportNow, running: Boolean, undo: (id: String) -> Unit) = TitledCard("Your imports") {
    now.overview.imports.forEachIndexed { i, record ->
        if (i > 0) RowDivider()
        val day = remember(record.createdAt) { Days.text(Days.dayKey(record.createdAt, ZoneId.systemDefault().id), "MMM d, yyyy") }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text("${record.sourceLabel} · $day", style = Theme.callout.copy(fontWeight = FontWeight.Medium))
                SmallPrint("${Words.formatCount(record.added)} added, ${Words.formatCount(record.merged)} filled in")
            }
            if (record.undoneAt != null) SmallPrint("Undone")
            else SmallPill("Undo", { undo(record.id) }, says = "Undo the import from ${record.sourceLabel}, $day", enabled = !running && now.undoing == null)
        }
    }
}
