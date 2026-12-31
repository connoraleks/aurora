package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.junit.Test

/** How a review is spoken of where friends see it, as on the website and the iPhone. */
class ReviewsTest {
    @Serializable
    private data class Card(val status: String, val rating: Int?, val review: String?, @SerialName("finished_on") val finishedOn: String?, val at: String)

    @Test fun `what they did with the book`() = replay<Card, String>("review-verb") { Reviews.verb(it.status, it.rating, it.review, it.finishedOn, it.at) }

    @Serializable
    private data class Left(val review: String?, val rating: Int?)

    @Test fun `what a cheer or an answer is about`() = replay<Left, String>("review-part") { ReviewPart.of(it.review, it.rating).key }

    @Test fun `the way to the replies`() = replay<Int, String>("reply-label") { Reviews.replyLabel(it) }

    @Test fun `why a reply didn't go up`() = replay<String, String>("reply-error") { Reviews.replyError(it) }
}
