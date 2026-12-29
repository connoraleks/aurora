package live.bookworms.app.book

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import live.bookworms.app.data.ReaderReview
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class ReaderReviewsTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val reported = mutableListOf<String>()

    private fun review(name: String, rating: Int? = 8, words: String? = null, spoilers: Boolean = false, status: String = "finished", waits: Boolean = false, mine: Double? = null, moods: List<String> = emptyList(), pace: String? = null) =
        ReaderReview(ReaderReview.Person(name.lowercase(), name.lowercase(), "$name Reed"), status, rating, words, spoilers, moods, pace, waits, mine)

    private fun show(vararg reviews: ReaderReview) {
        page.setContent { BookWormsTheme { Column(Modifier.verticalScroll(rememberScrollState())) { ReaderReviews(reviews.toList(), { reported += it.user.id }) } } }
        page.waitForIdle()
    }

    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun says(words: String) = page.onNodeWithText(words).assertExists()
    private fun isGone(words: String) = page.onNodeWithText(words).assertDoesNotExist()

    @Test fun `who, their stars and their words`() {
        show(review("Mara", 9, "The tides!", moods = listOf("dark", "hopeful"), pace = "fast"))
        says("With your people")
        says("Mara Reed finished it")
        page.onNodeWithContentDescription("4.5 stars").assertExists()
        says("Dark · hopeful · fast pace")
        says("The tides!")
        button("Report review").performClick()
        assertEquals(listOf("mara"), reported)
    }

    @Test fun `stars alone can't be reported`() {
        show(review("Mara", 9), review("Leo", 2, status = "did_not_finish"), review("Ana", 6, status = "reading"))
        says("Leo Reed didn't finish it")
        says("Ana Reed rated it")
        isGone("Report review")
    }

    @Test fun `spoilers stay covered until you tap`() {
        show(review("Mara", words = "Everybody drowns", spoilers = true))
        isGone("Everybody drowns")
        button("Contains spoilers. Show review").performClick()
        says("Everybody drowns")
        isGone("Contains spoilers. Show review")
    }

    @Test fun `while you're partway through, a review waits behind your shield`() {
        show(review("Mara", words = "Everybody drowns", spoilers = true, mine = 41.8))
        says("You're 41% through this one. Mara's review and its replies wait until you finish.")
        isGone("Everybody drowns")
        button("Show anyway").performClick()
        isGone("Everybody drowns")
        button("Contains spoilers. Show review").performClick()
        says("Everybody drowns")
    }

    @Test fun `stars have nothing to spoil`() {
        show(review("Mara", 9, mine = 41.8))
        page.onNodeWithContentDescription("4.5 stars").assertExists()
        isGone("Show anyway")
    }

    @Test fun `a buddy's opens when you finish too, and not before`() {
        show(review("Mara", null, waits = true, mine = 41.8))
        says("You're reading this together. What Mara thought opens when you finish too.")
        isGone("Show anyway")
        isGone("Report review")
    }

    @Test fun `the latest three, then all`() {
        show(*listOf("Mara", "Leo", "Ana", "Kim").map { review(it) }.toTypedArray())
        isGone("Kim Reed finished it")
        button("Show all 4").performScrollTo().performClick()
        says("Kim Reed finished it")
        button("Show fewer").assertExists()
    }

    @Test fun `every target takes a finger`() {
        show(review("Mara", words = "Yes", spoilers = true), review("Leo", words = "No", mine = 3.0), review("Ana", words = "Yes"))
        page.everyTargetIsBigEnough()
    }
}
