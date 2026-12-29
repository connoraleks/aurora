package live.bookworms.app.design

import android.graphics.Bitmap
import androidx.activity.ComponentActivity
import androidx.compose.runtime.Composable
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.isRoot
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.v2.runAndroidComposeUiTest
import com.github.takahirom.roborazzi.ExperimentalRoborazziApi
import com.github.takahirom.roborazzi.RoborazziOptions
import com.github.takahirom.roborazzi.captureRoboImage
import com.github.takahirom.roborazzi.captureScreenRoboImage
import java.io.File
import live.bookworms.app.data.Look
import live.bookworms.rules.PageTheme
import org.robolectric.RuntimeEnvironment

/** One way to look at a screen. */
private data class Way(val size: String, val theme: String, val text: Float = 1f)

/**
 * A phone, a small tablet, an open foldable and a large tablet; Night and Paper; text as it comes
 * and twice as large. Each value more than once, not every one with every other.
 */
private val ways = listOf(
    Way("411x891", "night"), Way("411x891", "paper"), Way("411x891", "paper", 2f),
    Way("600x960", "paper"), Way("841x701", "night"), Way("841x701", "night", 2f), Way("1280x800", "paper"),
)

/**
 * Draws a screen every way and holds it against the pictures in src/test/pictures.
 * `./gradlew :app:recordRoborazziDebug` makes them new; look at each before committing it.
 * [covers] are the ones a theme glows with. Those are drawn without the page's glow, which makes a picture ten times as heavy; [glow] keeps it
 * for the few that are about it. With `PICTURES_TO=<folder>` they go there instead, twice as sharp and all with it, for looking at.
 * [until] is what has to be on the page first, for a page that reads something from the phone or the service,
 * and [then] what's done with it before the picture.
 */
@OptIn(ExperimentalTestApi::class, ExperimentalRoborazziApi::class)
fun picture(name: String, look: Look = Look(), theme: PageTheme? = null, glow: Boolean = false, covers: List<Bitmap> = emptyList(), until: SemanticsMatcher? = null, then: ComposeUiTest.() -> Unit = {}, content: @Composable () -> Unit) {
    val elsewhere = System.getenv("PICTURES_TO")
    val worn = if (glow || elsewhere != null) look else look.copy(backdropStyle = "plain")
    for (way in ways) {
        val (w, h) = way.size.split("x")
        val turned = if (w.toInt() > h.toInt()) "land" else "port"
        RuntimeEnvironment.setQualifiers("w${w}dp-h${h}dp-$turned-${if (elsewhere == null) "mdpi" else "xhdpi"}")
        RuntimeEnvironment.setFontScale(way.text)
        val file = "$name-${way.size}-${way.theme}${if (way.text == 1f) "" else "-large"}.png"
        runAndroidComposeUiTest<ComponentActivity> {
            setContent { BookWormsTheme(worn.copy(theme = way.theme), theme, covers.takeIf { it.isNotEmpty() }?.let { GlowArt.of(it, w.toInt(), h.toInt()) }, content) }
            // A box that takes the cursor has it by now. Without the wait that was a matter of luck.
            waitForIdle()
            until?.let { shown -> waitUntil(timeoutMillis = 5_000) { waitForIdle(); onAllNodes(shown).fetchSemanticsNodes().isNotEmpty() } }
            then()
            waitForIdle()
            val to = File(elsewhere ?: "src/test/pictures", file)
            val options = RoborazziOptions(compareOptions = RoborazziOptions.CompareOptions(changeThreshold = 0.001f))
            // A sheet or a dialog is a window of its own, over the page.
            if (onAllNodes(isRoot()).fetchSemanticsNodes().size > 1) captureScreenRoboImage(to, options) else onRoot().captureRoboImage(to.path, roborazziOptions = options)
        }
    }
    RuntimeEnvironment.setFontScale(1f)
}
