package live.bookworms.app.share

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import androidx.activity.ComponentActivity
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isEnabled
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performSemanticsAction
import androidx.core.content.IntentCompat
import java.io.ByteArrayOutputStream
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.rules.Moment
import org.junit.Rule
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** A picture in one color, as the website would send it. */
internal fun png(color: Int, width: Int = 40, height: Int = 40): ByteArray = ByteArrayOutputStream().also {
    Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).apply { eraseColor(color) }.compress(Bitmap.CompressFormat.PNG, 100, it)
}.toByteArray()

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
abstract class OnPicture {
    @get:Rule val provider = ForgetsFolders()
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    protected val service = FakeBackend().apply { drawn = png(Color.RED) }
    protected val copies = copiesHere()
    protected val turn = StateRestorationTester(page)
    protected val files = PictureFiles(RuntimeEnvironment.getApplication())
    protected fun studio() = PictureStudio(service, files, copies, ME)
    protected val studio by lazy { studio() }
    protected var moment by mutableStateOf<Moment?>(null)
    protected val pictures get() = service.asked.filter { it.startsWith("picture") }

    /** Another one, as when the app was closed and opened. */
    protected var next by mutableStateOf<PictureStudio?>(null)

    protected fun show(of: Moment) {
        moment = of
        turn.setContent { BookWormsTheme { moment?.let { SharePictureSheet(it, next ?: studio, files) { moment = null } } } }
    }

    protected fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    protected fun there(what: SemanticsMatcher) = until { page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    protected fun gone(what: SemanticsMatcher) = until { page.onAllNodes(what).fetchSemanticsNodes().isEmpty() }
    protected fun button(name: String) = hasClickAction() and (hasText(name) or hasContentDescription(name))
    protected fun ready(name: String = "Share") = there(button(name) and isEnabled())
    protected fun tap(name: String) {
        ready(name)
        page.onNode(button(name)).performSemanticsAction(SemanticsActions.OnClick)
    }
    protected fun picked(name: String) = there(button(name) and isSelected())
    protected fun picture(says: String) = hasContentDescription(says) and SemanticsMatcher("is a picture") { it.config.getOrNull(SemanticsProperties.Role) == Role.Image }
    protected fun SemanticsNodeInteraction.alive() = fetchSemanticsNode().config.getOrNull(SemanticsProperties.LiveRegion) != null

    /** What went to the other app. */
    protected fun sent(): Intent? = shadowOf(page.activity).nextStartedActivity?.let { IntentCompat.getParcelableExtra(it, Intent.EXTRA_INTENT, Intent::class.java) }
    protected fun Intent.file(): Uri = IntentCompat.getParcelableExtra(this, Intent.EXTRA_STREAM, Uri::class.java)!!
    protected fun Uri.bytes(): ByteArray = page.activity.contentResolver.openInputStream(this)!!.use { it.readBytes() }
}
