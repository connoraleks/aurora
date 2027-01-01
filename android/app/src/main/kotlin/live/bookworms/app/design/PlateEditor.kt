package live.bookworms.app.design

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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import live.bookworms.rules.Bookplate
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif

/**
 * Makes, changes or removes a bookplate (BookplateEditorSection on the iPhone), what there is to say [about] it
 * under how it prints. A new one starts with the initials of [name]. What's [wrong] is why it couldn't be saved.
 * [make] and [remove] are what the two buttons say. It can't be changed unless it's [still].
 */
@Composable
internal fun PlateEditor(plate: Bookplate?, name: String, about: String, make: String, remove: String, wrong: String?, still: Boolean, change: ((Bookplate?) -> Bookplate?) -> Unit) {
    val sample = Bookplate.sample(name)
    FormPart(about, plate?.problem ?: wrong) { if (plate == null) Samples(sample.initials) else Sizes(plate) }
    if (plate == null) PillButton(make, { change { sample } }, Modifier.fillMaxWidth(), PillKind.Secondary, enabled = still)
    else Editor(plate, sample.initials, still, { to -> change { it?.to() } }, remove) { change { null } }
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
private fun Editor(plate: Bookplate, suggested: String, still: Boolean, change: (Bookplate.() -> Bookplate) -> Unit, says: String, remove: () -> Unit) {
    Part("Shape") {
        Choices("Shape", PlateFrame.entries, 3) { frame, place -> OutlinedChoice(frame.label, frame == plate.frame, { change { copy(frame = frame) } }, place, still) { BookplateView(plate.copy(frame = frame), Modifier.size(48.dp), decorative = true) } }
    }
    Part("Ink") { Inks("Ink", { it == plate.ink }, still) { change { copy(ink = it) } } }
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
    TextButton(says, remove, enabled = still, color = Theme.colors.danger, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
}

/** Every ink there is, a dab of each, in even rows. */
@Composable
internal fun Inks(name: String, picked: (PlateInk) -> Boolean, enabled: Boolean, pick: (PlateInk) -> Unit) = Across(56.dp, listOf(8, 4)) { across ->
    Choices(name, PlateInk.entries, across) { ink, place -> OutlinedChoice(ink.label, picked(ink), { pick(ink) }, place, enabled, named = false) { Dab(ink) } }
}

/** As they're printed, whatever is typed. */
private val Printed = InputTransformation {
    val typed = "${asCharSequence()}"
    val clean = Bookplate.cleanInitials(typed)
    if (clean != typed) replace(0, length, clean)
}

/** As many beside each other as fit, each at least [least] wide, or the most of [only] that do. */
@Composable
internal fun Across(least: Dp, only: List<Int>? = null, choices: @Composable (Int) -> Unit) = BoxWithConstraints {
    val fit = ((maxWidth + 8.dp) / (least + 8.dp)).toInt().coerceAtLeast(1)
    choices(only?.run { firstOrNull { it <= fit } ?: last() } ?: fit)
}

/** A dab of ink on the paper, so that the dark ones show on a dark page. */
@Composable
internal fun Dab(ink: PlateInk) = Box(Modifier.size(32.dp).background(color(Bookplate.PAPER), CircleShape).padding(6.dp).background(color(ink.color), CircleShape))
