package live.bookworms.app.design

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.material3.Text
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class SheetTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()
    private var closed = 0

    @Before fun shows() {
        page.setContent {
            BookWormsTheme { Box(Modifier.fillMaxSize()) { AppSheet("Look", { closed++ }) { repeat(30) { Text("Line $it", Modifier.height(60.dp)) } } } }
        }
        page.waitForIdle()
    }

    @Test fun `TalkBack scrolling back past the top leaves the sheet where it is`() {
        val top = page.onNodeWithText("Look").getUnclippedBoundsInRoot().top
        page.onNodeWithText("Line 14").performScrollTo()
        repeat(3) {
            page.onNode(hasScrollAction()).performSemanticsAction(SemanticsActions.ScrollBy) { scroll -> check(scroll(0f, -1_200f)) }
            page.waitForIdle()
        }
        assertEquals(top, page.onNodeWithText("Look").getUnclippedBoundsInRoot().top)
        assertEquals(0, closed)
    }

    @Test fun `a finger that pulls on from the top closes it`() {
        page.onNode(hasScrollAction()).performTouchInput { swipeDown(durationMillis = 150) }
        page.waitForIdle()
        assertEquals(1, closed)
    }
}
