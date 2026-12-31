package live.bookworms.app.friends

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.Overline
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.StampFace
import live.bookworms.app.design.Theme
import live.bookworms.app.design.tone
import live.bookworms.app.finish.staysStill
import live.bookworms.app.library.Notes
import live.bookworms.rules.Unlock
import live.bookworms.rules.Words

/** Shows what you just earned once nothing lies over the page, nobody types, and the stamp for a finished book has played. */
@Composable
internal fun TrophyTeller(trophies: Trophies, notes: Notes) {
    val card by trophies.card.collectAsStateWithLifecycle()
    val moment by notes.moment.collectAsStateWithLifecycle()
    // Once it's up it stays: it takes the page's focus itself.
    var up by rememberSaveable { mutableStateOf(false) }
    val none = card == null
    LaunchedEffect(none) { if (none) up = false }
    val shown = card ?: return
    if (up) {
        DisposableEffect(notes) {
            notes.covered(true)
            onDispose { notes.covered(false) }
        }
        return TrophyCard(shown, trophies::dismiss)
    }
    val quiet = moment == null && LocalWindowInfo.current.isWindowFocused && WindowInsets.ime.getBottom(LocalDensity.current) == 0
    LaunchedEffect(quiet) {
        if (!quiet) return@LaunchedEffect
        delay(QUIET_MS)
        up = true
    }
}

/** An achievement you just earned, or all you had earned before, over the whole screen (AchievementUnlockOverlay on the iPhone). A tap beside it closes it as its button does. */
@Composable
internal fun TrophyCard(card: Trophies.Card, close: () -> Unit) {
    val about = when (card) {
        is Trophies.Card.One -> card.unlock.id
        is Trophies.Card.Summary -> "before"
    }
    // The second of two quick taps would close the next one unseen.
    var ready by remember(about) { mutableStateOf(false) }
    LaunchedEffect(about) {
        delay(LANDED_MS)
        ready = true
    }
    val next = { if (ready) close() }
    // The one whose stamp landed. When the phone turns it doesn't land again.
    var landed by rememberSaveable { mutableStateOf<String?>(null) }
    val beside by rememberUpdatedState(next)
    // The page's, because the card's own window has one that comes and goes with it.
    val feel = LocalHapticFeedback.current
    Dialog(next, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        Box(Modifier.fillMaxSize().background(Theme.card.bg.copy(alpha = 0.72f)).pointerInput(Unit) { detectTapGestures { beside() } }.safeDrawingPadding().padding(28.dp), contentAlignment = Alignment.Center) {
            val shape = RoundedCornerShape(24.dp)
            Box(Modifier.widthIn(max = 380.dp).fillMaxWidth().clip(shape).background(Theme.card.surfaceRaised).border(1.dp, Theme.card.line, shape).pointerInput(Unit) { detectTapGestures {} }) {
                OnCard {
                    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 28.dp), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
                        key(about) {
                            Landing(landed == about, { landed = about; feel.performHapticFeedback(HapticFeedbackType.Confirm) }, turns = card is Trophies.Card.One) {
                                when (card) {
                                    is Trophies.Card.One -> StampFace(card.unlock.key, card.unlock.tone, 128.dp)
                                    is Trophies.Card.Summary -> Row(horizontalArrangement = Arrangement.spacedBy((-16).dp)) { for (one in highest(card.unlocks).take(3)) StampFace(one.key, one.tone, 76.dp) }
                                }
                            }
                        }
                        Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
                            when (card) {
                                is Trophies.Card.One -> {
                                    Overline("Achievement unlocked", shrinks = true)
                                    Says(card.unlock.title, card.unlock.text)
                                }
                                is Trophies.Card.Summary -> {
                                    val count = highest(card.unlocks).size
                                    Says("You've earned ${Words.formatCount(count)} ${if (count == 1) "achievement" else "achievements"}", "Book Worms now has achievements, and your reading so far already counts. Find them on your profile.")
                                }
                            }
                        }
                        PillButton(if ((card as? Trophies.Card.One)?.more == true) "Next" else "Nice", next, Modifier.padding(top = 4.dp))
                    }
                }
            }
        }
    }
}

/** Each achievement once, as far as you got in it. */
private fun highest(all: List<Unlock>): List<Unlock> = all.groupBy { it.key }.map { (_, levels) -> levels.maxBy { it.level } }

@Composable
private fun Says(title: String, about: String) {
    Text(title, textAlign = TextAlign.Center, style = Theme.display(26))
    Text(about, color = Theme.colors.inkMuted, textAlign = TextAlign.Center, style = Theme.callout)
}

/** It lands on the card as it's stamped, and is felt. Where the phone's animations are off it's only there. */
@Composable
private fun Landing(landed: Boolean, lands: () -> Unit, turns: Boolean, stamp: @Composable () -> Unit) {
    val still = staysStill()
    val pressed = remember { Animatable(if (still || landed) 1f else 0f) }
    val shown = remember { Animatable(if (landed) 1f else 0f) }
    LaunchedEffect(Unit) {
        if (landed) return@LaunchedEffect
        lands()
        launch { shown.animateTo(1f, tween(if (still) 200 else 120)) }
        // The iPhone's spring: 0.45 seconds, and it bounces a little.
        pressed.animateTo(1f, spring(dampingRatio = 0.6f, stiffness = 195f))
    }
    Box(Modifier.graphicsLayer {
        val scale = 1.6f - 0.6f * pressed.value
        scaleX = scale
        scaleY = scale
        if (turns) rotationZ = -14f * (1 - pressed.value)
        alpha = shown.value
    }) { stamp() }
}

/** A sheet that just closed has something to say first, such as the stamp for a finished book. */
private const val QUIET_MS = 400L
private const val LANDED_MS = 350L
