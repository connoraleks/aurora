package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.junit.Assert.assertNull
import org.junit.Test

class SuggestionsTest {
    @Serializable
    private data class Why(val reason: String, @SerialName("club_name") val club: String?, @SerialName("mutual_friends") val mutual: Int)

    @Test fun `says why like the website`() = replay<Why, String>("suggestion-label") { SuggestionReason.of(it.reason)!!.label(it.club, it.mutual) }

    @Test fun `offers what the website offers`() = replay<String, String>("suggestion-action") { SuggestionReason.of(it)!!.action }

    @Test fun `doesn't know a reason from later`() = assertNull(SuggestionReason.of("same_street"))
}
