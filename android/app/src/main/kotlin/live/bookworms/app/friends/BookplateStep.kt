package live.bookworms.app.friends

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.design.BookplateView
import live.bookworms.app.design.Choices
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.OutlinedChoice
import live.bookworms.app.design.Part
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.color
import live.bookworms.rules.Bookplate
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif

/** Makes, changes or removes your bookplate (BookplateEditorSection on the iPhone). */
@Composable
internal fun BookplateStep(parts: PageParts, close: () -> Unit) {
    val more by parts.your.pictureWaits.collectAsStateWithLifecycle()
    StepSheet(PageStep.Bookplate, parts.your, parts.notes, close, unfit = { it.bookplate?.problem != null }, more = more, send = parts.your::saveBookplate) { page ->
        val sample = Bookplate.sample(page.now.name)
        val plate = page.now.bookplate
        FormPart("A little emblem of your own. It signs your guestbook notes and stamps the pictures you share, like your library card. To use it as your picture too, choose Change picture in Settings.", plate?.problem ?: page.wrong) {
            if (plate == null) Samples(sample.initials) else Sizes(plate)
        }
        if (plate == null) PillButton("Make a bookplate", { page.change { it.copy(bookplate = sample) } }, Modifier.fillMaxWidth(), PillKind.Secondary, enabled = page.still)
        else Editor(plate, sample.initials, page.still, { change -> page.change { it.copy(bookplate = it.bookplate?.change()) } }) { page.change { it.copy(bookplate = null) } }
    }
}

@Composable
private fun Samples(initials: String) = Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
    for (plate in listOf(Bookplate(PlateFrame.Round, PlateInk.Oxblood, PlateMotif.Book, initials), Bookplate(PlateFrame.Seal, PlateInk.Forest, PlateMotif.Worm, initials), Bookplate(PlateFrame.Plate, PlateInk.Navy, PlateMotif.Moon, initials))) {
        BookplateView(plate, Modifier.size(64.dp), decorative = true)
    }
}

/** It as large as on a page, and as small as beside a name. */
@Composable
private fun Sizes(plate: Bookplate) {
    val large = @Composable { BookplateView(plate, Modifier.size(112.dp)) }
    val small = @Composable {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) { for (size in listOf(56, 36, 24)) BookplateView(plate, Modifier.size(size.dp), decorative = true) }
            Text("How it prints at each size. Small ones show the drawing alone.", color = Theme.colors.inkMuted, style = Theme.footnote)
        }
    }
    if (Theme.largeText) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        large()
        small()
    } else Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
        large()
        small()
    }
}

@Composable
private fun Editor(plate: Bookplate, suggested: String, still: Boolean, change: (Bookplate.() -> Bookplate) -> Unit, remove: () -> Unit) {
    Part("Shape") {
        Choices("Shape", PlateFrame.entries, 3) { frame, place -> OutlinedChoice(frame.label, frame == plate.frame, { change { copy(frame = frame) } }, place, still) { BookplateView(plate.copy(frame = frame), Modifier.size(48.dp), decorative = true) } }
    }
    Part("Ink") {
        // Eight of them, in even rows.
        Across(56.dp, listOf(8, 4)) { across -> Choices("Ink", PlateInk.entries, across) { ink, place -> OutlinedChoice(ink.label, ink == plate.ink, { change { copy(ink = ink) } }, place, still, named = false) { Dab(ink) } } }
    }
    Part("Drawing") {
        Across(48.dp) { across ->
            Choices("Drawing", PlateMotif.entries + null, across) { motif, place ->
                OutlinedChoice(motif?.label ?: "None, initials only", motif == plate.motif, { change { copy(motif = motif) } }, place, still, named = false) {
                    if (motif == null) BasicText("None", style = Theme.footnote.copy(color = Theme.colors.inkMuted), maxLines = 1, autoSize = TextAutoSize.StepBased(6.sp, Theme.footnote.fontSize, 0.5.sp)) else BookplateView(Bookplate(PlateFrame.Round, plate.ink, motif), Modifier.size(36.dp), decorative = true)
                }
            }
        }
    }
    Part("Initials", "Up to ${Bookplate.MOST_INITIALS} letters or numbers. Leave it empty for the drawing alone.") {
        val field = rememberTextFieldState(plate.initials)
        GlassField(
            field, suggested.ifEmpty { "AB" }, Modifier.widthIn(max = 160.dp), name = "Initials", enabled = still, typed = Printed, keyboard = KeyboardOptions(KeyboardCapitalization.Characters, autoCorrectEnabled = false, imeAction = ImeAction.Done),
            onChange = { "${field.text}".let { now -> if (now != plate.initials) change { copy(initials = now) } } },
        )
    }
    TextButton("Remove bookplate", remove, enabled = still, color = Theme.colors.danger, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
}

/** As they're printed, whatever is typed. */
private val Printed = InputTransformation {
    val typed = "${asCharSequence()}"
    val clean = Bookplate.cleanInitials(typed)
    if (clean != typed) replace(0, length, clean)
}

/** As many beside each other as fit, each at least [least] wide, or the most of [only] that do. */
@Composable
private fun Across(least: Dp, only: List<Int>? = null, choices: @Composable (Int) -> Unit) = BoxWithConstraints {
    val fit = ((maxWidth + 8.dp) / (least + 8.dp)).toInt().coerceAtLeast(1)
    choices(only?.run { firstOrNull { it <= fit } ?: last() } ?: fit)
}

/** A dab of ink on the paper, so that the dark ones show on a dark page. */
@Composable
private fun Dab(ink: PlateInk) = Box(Modifier.size(32.dp).background(color(Bookplate.PAPER), CircleShape).padding(6.dp).background(color(ink.color), CircleShape))
