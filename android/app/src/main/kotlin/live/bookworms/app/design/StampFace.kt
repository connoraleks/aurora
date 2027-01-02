package live.bookworms.app.design

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import live.bookworms.app.R
import live.bookworms.rules.StampTone
import live.bookworms.rules.Tokens

private val icons = mapOf(
    "beginnings" to R.drawable.stamp_beginnings, "bookworm" to R.drawable.stamp_bookworm, "page_turner" to R.drawable.stamp_page_turner,
    "on_a_roll" to R.drawable.stamp_on_a_roll, "ring_closer" to R.drawable.stamp_ring_closer, "regular" to R.drawable.stamp_regular,
    "goal_getter" to R.drawable.stamp_goal_getter, "overachiever" to R.drawable.stamp_overachiever, "every_which_way" to R.drawable.stamp_every_which_way,
    "read_and_listen" to R.drawable.stamp_read_and_listen, "doorstopper" to R.drawable.stamp_doorstopper, "quick_read" to R.drawable.stamp_quick_read,
    "time_traveller" to R.drawable.stamp_time_traveller, "series_finisher" to R.drawable.stamp_series_finisher, "back_for_more" to R.drawable.stamp_back_for_more,
    "explorer" to R.drawable.stamp_explorer, "critic" to R.drawable.stamp_critic, "cheerleader" to R.drawable.stamp_cheerleader,
    "crowd_favourite" to R.drawable.stamp_crowd_favourite, "ready_for_book_club" to R.drawable.stamp_ready_for_book_club, "perfect_attendance" to R.drawable.stamp_perfect_attendance,
    "conversation_starter" to R.drawable.stamp_conversation_starter, "matchmaker" to R.drawable.stamp_matchmaker, "kingmaker" to R.drawable.stamp_kingmaker,
    "recruiter" to R.drawable.stamp_recruiter, "buddy_read" to R.drawable.stamp_buddy_read, "founding_member" to R.drawable.stamp_founding_member,
    "pace_setter" to R.drawable.stamp_pace_setter, "photo_finish" to R.drawable.stamp_photo_finish, "league_champion" to R.drawable.stamp_league_champion,
    "duelist" to R.drawable.stamp_duelist, "good_sport" to R.drawable.stamp_good_sport, "quest_party" to R.drawable.stamp_quest_party,
    "night_owl" to R.drawable.stamp_night_owl, "early_bird" to R.drawable.stamp_early_bird, "weekend_binge" to R.drawable.stamp_weekend_binge,
    "comeback" to R.drawable.stamp_comeback, "know_when_to_fold" to R.drawable.stamp_know_when_to_fold, "new_year" to R.drawable.stamp_new_year,
)

/** The drawing on an achievement's stamp, and a medal for one this version doesn't know. */
@DrawableRes
fun stampIcon(key: String): Int = icons[key] ?: R.drawable.stamp_any

private val Ink = Color(0xFF1D1611)

/**
 * An achievement as a struck metal seal, with the light crossing it from the top left; one that's still
 * to earn is a dashed outline (AchievementStamp on the iPhone). What stands beside it says what it is.
 */
@Composable
fun StampFace(key: String, tone: StampTone, size: Dp, modifier: Modifier = Modifier) = StampFace(stampIcon(key), tone, size, modifier)

/** The same with any [drawing] on it. */
@Composable
fun StampFace(@DrawableRes drawing: Int, tone: StampTone, size: Dp, modifier: Modifier = Modifier) {
    val icon = painterResource(drawing)
    val colors = Theme.colors
    Spacer(modifier.size(size).drawWithCache {
        val unit = this.size.minDimension / 100
        val whole = Rect(Offset.Zero, this.size)
        if (tone == StampTone.Locked) {
            val dashes = Stroke(2 * unit, pathEffect = PathEffect.dashPathEffect(floatArrayOf(4 * unit, 5 * unit)))
            onDrawBehind {
                drawCircle(colors.lineStrong, 44 * unit, style = dashes)
                symbol(icon, colors.inkFaint, unit)
            }
        } else {
            val seal = seal(whole.center, unit)
            val metal = if (tone == StampTone.Aurora) Brush.linearGradient(colors.aurora, Offset.Zero, whole.bottomRight) else metal(tone, whole)
            val shine = Brush.radialGradient(listOf(Color.White.copy(alpha = 0.45f), Color.White.copy(alpha = 0f)), Offset(35 * unit, 30 * unit), 60 * unit)
            val dots = Stroke(0.8f * unit, pathEffect = PathEffect.dashPathEffect(floatArrayOf(2 * unit, 2.5f * unit)))
            onDrawBehind {
                // It lies on the page.
                translate(top = 2 * unit) { drawPath(seal, Color.Black.copy(alpha = 0.22f)) }
                drawPath(seal, metal)
                // The ring and the drawing are pressed in: the light catches their lower edges.
                drawCircle(Color.White.copy(alpha = 0.45f), 34 * unit, center.copy(y = center.y + 1.2f * unit), style = Stroke(0.9f * unit))
                drawCircle(Ink.copy(alpha = 0.35f), 34 * unit, style = Stroke(1.5f * unit))
                drawCircle(Ink.copy(alpha = 0.2f), 30 * unit, style = dots)
                translate(top = 1.2f * unit) { symbol(icon, Color.White.copy(alpha = 0.5f), unit) }
                symbol(icon, Ink.copy(alpha = 0.78f), unit)
                drawPath(seal, shine)
            }
        }
    })
}

private const val SYMBOL = 36

private fun DrawScope.symbol(icon: Painter, tint: Color, unit: Float) {
    val across = SYMBOL * unit
    translate((size.width - across) / 2, (size.height - across) / 2) { with(icon) { draw(Size(across, across), colorFilter = ColorFilter.tint(tint)) } }
}

/** A bright band crosses the metal, as light does on a coin. */
private fun metal(tone: StampTone, whole: Rect): Brush {
    val at = tone.ordinal - StampTone.Bronze.ordinal
    val (light, base, dark) = listOf(Tokens.stampLight, Tokens.stamp, Tokens.stampDark).map { Color(it[at]) }
    return Brush.linearGradient(0f to light, 0.4f to base, 0.51f to light, 0.62f to base, 1f to dark, start = Offset(whole.width * 0.05f, 0f), end = Offset(whole.width * 0.95f, whole.height))
}

/** The same gold on a thin frame, where a bright band would be all there is to see. */
internal val goldFrame = StampTone.Gold.ordinal.minus(StampTone.Bronze.ordinal).let { at -> Brush.linearGradient(0f to Color(Tokens.stampLight[at]), 0.45f to Color(Tokens.stamp[at]), 1f to Color(Tokens.stampDark[at])) }

/** A gold star on the corner of somebody's favorite. */
@Composable
internal fun GoldStar(modifier: Modifier = Modifier) = Box(modifier.size(24.dp).background(goldFrame, CircleShape), contentAlignment = Alignment.Center) {
    Icon(painterResource(R.drawable.star_filled), null, Modifier.size(15.dp), tint = Ink)
}

private const val BUMPS = 18

/** A circle with a scalloped rim, like a wax seal. */
private fun seal(center: Offset, unit: Float) = Path().apply {
    addOval(Rect(center, 43 * unit))
    for (i in 0 until BUMPS) {
        val turn = i * 2 * PI / BUMPS
        addOval(Rect(center + Offset((cos(turn) * 43).toFloat(), (sin(turn) * 43).toFloat()) * unit, 7 * unit))
    }
}
