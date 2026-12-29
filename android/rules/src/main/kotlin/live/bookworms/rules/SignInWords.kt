package live.bookworms.rules

import java.util.Locale

/**
 * Words for a sign-in error, about the step the person is on (authErrorMessage in
 * src/domain/auth.ts, SignInErrors on the iPhone). Never the service's own words.
 */
object SignInWords {
    enum class Action { SendCode, VerifyCode, Password, Other }

    const val OFFLINE = "Couldn't reach Book Worms. Try again in a moment."
    const val TOO_MANY = "Too many tries. Wait a minute and try again."
    const val BAD_EMAIL = "Enter a valid email address."
    const val EMAIL_NOT_SENT = "We couldn't email your code just now. Try again in a few minutes."
    const val BAD_CODE = "That code didn't work. Check the latest email, or send a new one."
    const val BAD_PASSWORD = "That password isn't right. Try again, or email yourself a code."
    const val SERVER_DOWN = "Something went wrong on our end. Try again in a moment."
    const val CANCELED = "Sign-in was canceled."

    /** No address is longer, and the pattern below runs out of memory on a pasted page. */
    private const val LONGEST_EMAIL = 254

    private val email = Regex("""(?:[A-Za-z0-9_'+\-]+\.)*[A-Za-z0-9_'+\-]*[A-Za-z0-9_+-]@(?:[A-Za-z0-9][A-Za-z0-9\-]*\.)+[A-Za-z]{2,}""")

    /** The website's check, so both refuse the same addresses before anything is sent. */
    fun isValidEmail(address: String): Boolean = address.length <= LONGEST_EMAIL && email.matches(address)

    /** [status] is null or 0 when no answer came back at all. */
    fun message(status: Int?, code: String, text: String, action: Action): String = when {
        status == null || status == 0 -> OFFLINE
        status == 429 || code.startsWith("over_") -> TOO_MANY
        code == "email_address_invalid" || (code == "validation_failed" && "email" in text.lowercase(Locale.ROOT)) -> BAD_EMAIL
        status >= 500 -> if (action == Action.SendCode) EMAIL_NOT_SENT else SERVER_DOWN
        action == Action.VerifyCode -> BAD_CODE
        action == Action.Password -> BAD_PASSWORD
        else -> SERVER_DOWN
    }
}
