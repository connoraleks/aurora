package live.bookworms.app.settings

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.BookplateView
import live.bookworms.app.design.Drawings
import live.bookworms.app.design.EvenGrid
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.LocalPhotos
import live.bookworms.app.design.Part
import live.bookworms.app.design.PhonePhotos
import live.bookworms.app.design.PictureView
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.bleeds
import live.bookworms.app.design.pictureCircle
import live.bookworms.rules.ReadyPicture
import live.bookworms.rules.StarterPicture

/** The one place to choose your picture: a photo, a drawing in a color, or your bookplate (ProfilePictureSheet on the iPhone). [url] is the one you have, and [first] a drawing it opens on. */
@Composable
internal fun ProfilePictureSheet(model: PictureChooser, url: String?, name: String, first: ReadyPicture? = null, close: () -> Unit) {
    LaunchedEffect(model) { model.comes(url, first) }
    val still = !model.busy
    AppSheet(
        "Profile picture", {
            model.goes()
            close()
        },
        unsaved = model.changed, done = model.done(model.changed), full = true,
        action = SheetAction("Save", working = model.busy, enabled = model.changed && !model.opening, run = model::save), save = model::save,
    ) {
        FormPart(wrong = model.wrong) {
            val top = @Composable {
                Preview(model, url, name)
                Ways(model, still)
            }
            if (Theme.largeText) Column(verticalArrangement = Arrangement.spacedBy(16.dp)) { top() }
            else Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) { top() }
        }
        Part("Color") { Colors(model.color, still, model::tint) }
        Part("Pictures") { Pictures(model, still) }
    }
}

@Composable
private fun Preview(model: PictureChooser, url: String?, name: String) {
    val size = Modifier.size(104.dp)
    val plate = model.plate
    when (val now = model.choice) {
        is PictureChoice.Drawing -> PictureView(ReadyPicture(now.name, model.color), size)
        is PictureChoice.Photo -> Image(remember(now) { now.photo.image.asImageBitmap() }, "Your photo", size.pictureCircle(), contentScale = ContentScale.Crop)
        else -> if (now == PictureChoice.Plate && plate != null) PictureView(plate, size) else Avatar(url, name, size.semantics {
            contentDescription = "Your picture now"
            role = Role.Image
        })
    }
}

@Composable
private fun Ways(model: PictureChooser, still: Boolean) = Column(Modifier.width(IntrinsicSize.Max), Arrangement.spacedBy(8.dp)) {
    val context = LocalContext.current.applicationContext
    val photos = LocalPhotos.current ?: remember(context) { PhonePhotos.square(context) }
    val gallery = rememberLauncherForActivityResult(PickVisualMedia()) { picture -> if (picture != null) model.open { photos.open(picture) } }
    PillButton(
        if (model.opening) "Opening…" else "Upload a photo", { gallery.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly)) }, kind = PillKind.Secondary, enabled = still && !model.opening, sides = 16.dp,
        icon = { TextIcon(R.drawable.picture, 20.dp, Theme.colors.ink) },
    )
    val plate = model.plate ?: return@Column
    val on = model.choice == PictureChoice.Plate
    PillButton(
        "Use my bookplate", { model.take(PictureChoice.Plate) }, Modifier.semantics { selected = on }.then(if (on) Modifier.border(2.dp, Theme.colors.ink, CircleShape) else Modifier),
        PillKind.Secondary, enabled = still, sides = 16.dp, icon = { BookplateView(plate, Modifier.size(24.dp), decorative = true) },
    )
}

private val Dot = 28.dp

/** The dots line up with the words above them, and each takes a finger around it. */
@Composable
private fun Colors(now: String, still: Boolean, pick: (String) -> Unit) = BoxWithConstraints(Modifier.bleeds(8.dp)) {
    val drawings = Drawings.of(LocalContext.current)
    val across = if (maxWidth / StarterPicture.colors.size >= 48.dp) StarterPicture.colors.size else 4
    val each = (maxWidth / across).coerceAtMost(64.dp)
    Column(Modifier.semantics { contentDescription = "Color" }.selectableGroup()) {
        for (row in StarterPicture.colors.chunked(across)) Row {
            for (color in row) Box(
                Modifier.size(each, 48.dp).clip(CircleShape).selectable(color == now, enabled = still, role = Role.RadioButton) { pick(color) }.semantics { contentDescription = drawings.colorName(color) }.padding(start = 8.dp),
                Alignment.CenterStart,
            ) { Box(Modifier.size(Dot).ringed(color == now).background(drawings.back(color), CircleShape).border(1.dp, Theme.colors.line, CircleShape)) }
        }
    }
}

/** Twelve of them, in even rows. */
@Composable
private fun Pictures(model: PictureChooser, still: Boolean) {
    val drawings = Drawings.of(LocalContext.current)
    EvenGrid(StarterPicture.pictures, { if (it >= 480.dp) 6 else 4 }, { it }, Modifier.semantics { contentDescription = "Pictures" }.selectableGroup(), gap = 14.dp, under = 14.dp) { name ->
        val on = model.choice == PictureChoice.Drawing(name)
        PictureView(
            ReadyPicture(name, model.color),
            Modifier.ringed(on).clip(CircleShape).selectable(on, enabled = still, role = Role.RadioButton) { model.take(PictureChoice.Drawing(name)) }.semantics { contentDescription = drawings.name(name) },
            decorative = true,
        )
    }
}

/** A ring round what's picked, a little way out from it. */
@Composable
private fun Modifier.ringed(picked: Boolean): Modifier {
    val ink = Theme.colors.ink
    return if (picked) drawBehind { drawCircle(ink, size.minDimension / 2 + 4.5.dp.toPx(), style = Stroke(2.5.dp.toPx())) } else this
}
