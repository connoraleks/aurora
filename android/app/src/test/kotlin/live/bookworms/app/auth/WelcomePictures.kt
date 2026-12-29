package live.bookworms.app.auth

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.UsernameTaken
import live.bookworms.app.design.PictureView
import live.bookworms.app.design.page
import live.bookworms.app.design.picture
import live.bookworms.rules.HeardFrom
import live.bookworms.rules.ReadyPicture
import live.bookworms.rules.StarterPicture
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.shadows.ShadowLooper.idleMainLooper

@RunWith(RobolectricTestRunner::class)
class WelcomePictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", hasPassword = false)).apply { me = Me("sam", "sam") }
    private val model = WelcomeModel(service, ME, "sam@example.com", draw = { byteArrayOf(1) })

    @Test fun `as it opens`() {
        idleMainLooper()
        picture("welcome") { WelcomeScreen(model) {} }
    }

    @Test fun `filled in, with a taken username`() {
        service.before = { if (it.startsWith("completeProfile")) throw UsernameTaken() }
        idleMainLooper()
        model.name.setTextAndPlaceCursorAtEnd("Sam Reed")
        model.choose(HeardFrom.Club)
        model.save()
        idleMainLooper()
        picture("welcome-taken") { WelcomeScreen(model) {} }
    }

    /** In the order and color of the iPhone's own (docs/profile-pictures/ios-picker-iphone.jpg). */
    @Test fun `all twelve drawings`() = picture("drawings") {
        Box(Modifier.page(), contentAlignment = Alignment.TopCenter) {
            FlowRow(Modifier.padding(24.dp), Arrangement.spacedBy(12.dp), Arrangement.spacedBy(12.dp), maxItemsInEachRow = 4) {
                for (drawing in StarterPicture.pictures) PictureView(ReadyPicture(drawing, "teal"), Modifier.size(80.dp))
            }
        }
    }
}
