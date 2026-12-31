package live.bookworms.app.share

import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.BuildConfig
import live.bookworms.app.R
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Hint
import live.bookworms.app.design.NO_SHARING
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.copyPicture
import live.bookworms.app.design.sharePicture
import live.bookworms.rules.Moment
import live.bookworms.rules.PictureLook
import live.bookworms.rules.PictureShape

/** Something of your reading as a picture (SharePictureSheet on the iPhone): how it looks, and the ways to give it to somebody. [options] are what else there is to choose, and [below] stands under it all. One that opens in the look [start] keeps what's picked to itself, and others stay as they were. */
@Composable
fun SharePictureSheet(moment: Moment, studio: PictureStudio, title: String = "Share as picture", options: (@Composable () -> Unit)? = null, start: PictureLook? = null, below: (@Composable () -> Unit)? = null, close: () -> Unit) {
    // A cut-out opens in Paper, which stands out on most photos, whatever other pictures wear. (What a sheet's own inside remembers is gone once Android closes the app.)
    var own by rememberSaveable(moment.plain) { mutableStateOf(start ?: PictureLook.Paper.takeIf { moment.cutOut }) }
    AppSheet(
        title,
        close = {
            studio.done()
            close()
        },
        way = "Close",
    ) { SharePicture(moment, studio, own, options, below) { own = it } }
}

/** How well your ratings match a [friendId]'s, as a picture. It names nobody unless you switch both your first names on. */
@Composable
internal fun ReadingMatchSheet(friendId: String, studio: PictureStudio, close: () -> Unit) {
    var named by rememberSaveable { mutableStateOf(false) }
    val match = Moment.Match(friendId, named)
    SharePictureSheet(match, studio, match.label, { SwitchRow(Moment.Match.NAMES, null, named, { named = it }) }, close = close)
}

/** What's on that sheet. [own] is the look of a picture that doesn't wear the one you picked last. */
@Composable
internal fun SharePicture(moment: Moment, studio: PictureStudio, own: PictureLook? = null, options: (@Composable () -> Unit)? = null, below: (@Composable () -> Unit)? = null, dress: (PictureLook) -> Unit = {}) {
    val drawing by studio.drawing.collectAsStateWithLifecycle()
    val last by studio.style.collectAsStateWithLifecycle()
    val style = last ?: PictureStyle()
    val look = own ?: style.look
    // A passage can be too long for a shape, which the website would only say after drawing.
    val cant = if (moment.cutOut) null else moment.problem(style.shape)
    LaunchedEffect(moment, last, look) { if (last != null && cant == null) studio.draw(Wanted(moment, if (moment.cutOut) PictureShape.Square else style.shape, look)) }
    val shown = if (cant != null) Drawing(wrong = cant) else drawing.takeIf { it.wanted?.moment?.plain == moment.plain }?.let { if (it.wanted?.moment == moment) it else it.copy(busy = true) } ?: Drawing(busy = true)
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Preview(moment, shown, if (moment.cutOut) null else style.shape.aspect, studio::again)
        if (!moment.cutOut) Segments("Shape", PictureShape.entries, style.shape, { it.label }) { studio.pick(style.copy(shape = it)) }
        Segments("Look", PictureLook.entries, look, { it.label }) { if (own != null) dress(it) else studio.pick(style.copy(look = it)) }
        if (options != null) options()
        if (shown.file != null) Ways(moment, shown, studio.files, studio::save)
        Hint(moment.note)
        if (below != null) below()
    }
}

@Composable
private fun Preview(moment: Moment, drawing: Drawing, aspect: Float?, again: () -> Unit) {
    val corners = RoundedCornerShape(18.dp)
    val image = drawing.image
    val wrong = drawing.wrong
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        if (wrong != null) {
            Column(Modifier.fillMaxWidth().clip(corners).background(Theme.colors.surfaceSunken).border(1.dp, Theme.colors.line, corners).padding(20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Text(wrong, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.ink, textAlign = TextAlign.Center, style = Theme.callout)
                if (drawing.again) TextButton("Try again", again, color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            }
            return@Box
        }
        // A bookmark's own shape is known once it's there.
        val shape = aspect ?: image?.let { it.width.toFloat() / it.height } ?: 0.6f
        Box(
            Modifier.heightIn(max = 440.dp).aspectRatio(shape).clip(corners).background(if (moment.cutOut) Theme.colors.accentSoft else Theme.colors.surfaceSunken).border(1.dp, Theme.colors.line, corners),
            contentAlignment = Alignment.Center,
        ) {
            if (image != null) {
                val picture = remember(image) { image.asImageBitmap() }
                Image(picture, moment.alt, Modifier.fillMaxSize().padding(if (moment.cutOut) 16.dp else 0.dp).alpha(if (drawing.busy) 0.5f else 1f), contentScale = ContentScale.Fit)
            }
            if (drawing.busy) CircularProgressIndicator(Modifier.size(32.dp).semantics { contentDescription = "Drawing the picture" }, color = Theme.colors.ink, strokeWidth = 3.dp)
        }
    }
}

/** They stay in place, off, while the next picture is drawn, so changing the look doesn't move the page. */
@Composable
private fun Ways(moment: Moment, drawing: Drawing, files: PictureFiles, save: () -> Unit) {
    val context = LocalContext.current
    val file = drawing.file ?: return
    var copied by remember(file) { mutableStateOf(false) }
    var nobody by remember(file) { mutableStateOf(false) }
    val ready = !drawing.busy
    // Its words change once it's done, and TalkBack says so.
    val wide = Modifier.fillMaxWidth()
    val telling = wide.semantics { liveRegion = LiveRegionMode.Polite }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        if (moment.cutOut) PillButton(
            if (copied) "Copied" else "Copy",
            {
                context.copyPicture(files.address(file))
                copied = true
            },
            telling, enabled = ready, icon = { ButtonIcon(if (copied) R.drawable.check else R.drawable.copy, PillKind.Primary) },
        )
        val kind = if (moment.cutOut) PillKind.Secondary else PillKind.Primary
        PillButton("Share", { nobody = !context.sharePicture(files.address(file), moment.link(BuildConfig.WEBSITE), moment.alt) }, wide, kind, ready, icon = { ButtonIcon(R.drawable.share, kind) })
        if (nobody) Why(NO_SHARING)
        val saved = drawing.saving == PhotoSave.Saved
        PillButton(
            if (saved) "Saved to your photos" else "Save to your photos", save, telling, PillKind.Secondary, ready && !saved, working = drawing.saving == PhotoSave.Saving,
            icon = { ButtonIcon(if (saved) R.drawable.check else R.drawable.download, PillKind.Secondary) },
        )
        if (drawing.saving == PhotoSave.Failed) Why("The picture couldn't be saved. Try again.")
    }
}

@Composable
internal fun Why(words: String) = Text(words, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.ink, style = Theme.callout)

@Composable
internal fun ButtonIcon(@DrawableRes icon: Int, kind: PillKind) = Icon(painterResource(icon), null, Modifier.size(20.dp), tint = if (kind == PillKind.Primary) Theme.colors.primaryInk else Theme.card.ink)
