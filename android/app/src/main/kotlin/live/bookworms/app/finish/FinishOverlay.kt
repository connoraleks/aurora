package live.bookworms.app.finish

import android.provider.Settings
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.design.Theme
import live.bookworms.app.library.FinishPlay
import live.bookworms.app.library.Notes
import live.bookworms.rules.FinishMoment

/**
 * The stamp that lands when you finish a book, with or without confetti behind it (FinishMomentViews
 * on the iPhone). It [buzzes] as it lands, and takes no taps. TalkBack skips it, because the note says the book is finished.
 * [above]: it's on a sheet, and the one on the page under that stays away.
 */
@Composable
fun FinishOverlay(notes: Notes, buzzes: Boolean, modifier: Modifier = Modifier, above: Boolean = false) {
    if (above) DisposableEffect(notes) {
        notes.shownAbove.value = true
        onDispose { notes.shownAbove.value = false }
    }
    val play by notes.moment.collectAsStateWithLifecycle()
    val elsewhere by notes.shownAbove.collectAsStateWithLifecycle()
    if (above == elsewhere) play?.let { key(it) { Playing(it, buzzes, notes::played, modifier) } }
}

@Composable
private fun Playing(play: FinishPlay, buzzes: Boolean, played: () -> Unit, modifier: Modifier) {
    val still = staysStill()
    val feel = LocalHapticFeedback.current
    var on by remember { mutableStateOf(false) }
    val pressed = remember { Animatable(if (still) 1f else 0f) }
    val shown = remember { Animatable(0f) }
    val fall = remember { Animatable(0f) }
    LaunchedEffect(play) {
        // The phone turned meanwhile. It landed once, and that's enough.
        if (play.begun) return@LaunchedEffect played()
        // The sheet it was saved from is still sliding away.
        delay(AFTER_MS)
        play.begun = true
        on = true
        if (buzzes) feel.performHapticFeedback(HapticFeedbackType.Confirm)
        coroutineScope {
            launch { shown.animateTo(1f, tween(if (still) 250 else 120)) }
            // The iPhone's spring: 0.3 seconds, and it bounces a little.
            launch { pressed.animateTo(1f, spring(dampingRatio = 0.6f, stiffness = 440f)) }
            launch { fall.animateTo(play.style.ms.toFloat(), tween(play.style.ms, easing = LinearEasing)) }
            delay(play.style.ms - LEAVING_MS)
            launch { shown.animateTo(0f, tween(LEAVING_MS.toInt())) }
            delay(LEAVING_MS)
        }
        played()
    }
    if (!on) return
    Box(modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        if (play.style == FinishMoment.Confetti && !still) Confetti({ fall.value }, Modifier.fillMaxSize())
        Stamp(
            play.date,
            Modifier.graphicsLayer {
                val scale = 1.7f - 0.7f * pressed.value
                scaleX = scale
                scaleY = scale
                rotationZ = -14f * (1 - pressed.value)
                alpha = shown.value
            },
        )
    }
}

/** The phone's animations are off. */
@Composable
internal fun staysStill(): Boolean {
    val context = LocalContext.current
    return remember { Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }
}

/** Two rings, FINISHED across the middle and the day under it. It's a picture, so its words don't grow. */
@Composable
internal fun Stamp(date: String, modifier: Modifier = Modifier, size: Dp = 184.dp) {
    val ink = Theme.card.accent
    val density = LocalDensity.current
    fun words(high: Dp, weight: FontWeight, apart: Dp) = with(density) { TextStyle(color = ink, fontSize = high.toSp(), fontWeight = weight, letterSpacing = apart.toSp(), textAlign = TextAlign.Center) }
    Box(
        modifier.clearAndSetSemantics { testTag = "stamp" }.size(size).rotate(-10f)
            .dropShadow(CircleShape, Shadow(radius = 14.dp, color = Color.Black, offset = DpOffset(0.dp, 6.dp), alpha = 0.25f))
            .background(Theme.card.bg.copy(alpha = 0.96f), CircleShape)
            .padding(size * 0.03f).border(size * 0.02f, ink, CircleShape)
            .padding(size * 0.06f).border(1.5.dp, ink, CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        Column(Modifier.offset(y = -size * 0.02f).width(size * 0.62f), verticalArrangement = Arrangement.spacedBy(size * 0.035f), horizontalAlignment = Alignment.CenterHorizontally) {
            Icon(painterResource(R.drawable.book), null, Modifier.size(size * 0.15f), tint = ink)
            Line(ink)
            val most = with(density) { (size * 0.14f).toSp() }
            BasicText("FINISHED", style = words(size * 0.14f, FontWeight.Black, size * 0.012f), maxLines = 1, autoSize = TextAutoSize.StepBased(most * 0.6f, most, most * 0.02f))
            Line(ink)
            BasicText(date, style = words(size * 0.065f, FontWeight.Bold, 1.5.dp), maxLines = 1)
        }
    }
}

@Composable
private fun Line(ink: Color) = Box(Modifier.width(184.dp).height(1.5.dp).background(ink))

private val pieces = FinishMoment.confetti()
private val dropping = CubicBezierEasing(0.3f, 0.5f, 0.6f, 1f)

/** The same pieces every time, falling the height of the screen. [now] is in milliseconds. */
@Composable
internal fun Confetti(now: () -> Float, modifier: Modifier) {
    val tones = listOf(Theme.colors.accent, Theme.colors.primary, Theme.colors.success, Theme.colors.inkMuted)
    Canvas(modifier.clearAndSetSemantics { testTag = "confetti" }) {
        for (piece in pieces) {
            val done = dropping.transform(((now() - piece.delayMs) / piece.durationMs).coerceIn(0f, 1f))
            if (done <= 0f || done >= 1f) continue
            val width = piece.size.dp.toPx()
            val height = Math.round(piece.size * 1.6).toInt().dp.toPx()
            val middle = Offset(size.width * (piece.left / 100).toFloat() + piece.drift.dp.toPx() * done, -40.dp.toPx() + (size.height + 80.dp.toPx()) * done)
            rotate(piece.turn * done, middle) {
                drawRoundRect(tones[piece.tone], middle - Offset(width / 2, height / 2), Size(width, height), CornerRadius(1.dp.toPx()))
            }
        }
    }
}

private const val AFTER_MS = 400L
private const val LEAVING_MS = 450L
