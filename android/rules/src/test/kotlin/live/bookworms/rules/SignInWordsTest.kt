package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class SignInWordsTest {
    @Serializable
    data class Question(val status: Int?, val code: String, val text: String, val action: Step)

    @Serializable
    enum class Step(val action: SignInWords.Action) {
        @SerialName("send-code") SendCode(SignInWords.Action.SendCode),
        @SerialName("verify-code") VerifyCode(SignInWords.Action.VerifyCode),
        @SerialName("password") Password(SignInWords.Action.Password),
    }

    @Test
    fun `explains an error as the website does`() = replay<Question, String>("sign-in-words") {
        SignInWords.message(it.status, it.code, it.text, it.action.action)
    }

    @Test
    fun `never shows Supabase's own words`() = assertEquals(
        "Something went wrong on our end. Try again in a moment.",
        SignInWords.message(400, "bad_oauth_state", "OAuth state parameter missing", SignInWords.Action.Other),
    )

    @Test
    fun `takes the addresses the website takes`() = replay<String, Boolean>("emails") { SignInWords.isValidEmail(it) }

    @Test
    fun `says no to a whole page pasted as an address`() = assertFalse(SignInWords.isValidEmail("a.".repeat(2000) + "a@example.com"))
}
