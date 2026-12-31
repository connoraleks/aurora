package live.bookworms.app.auth

import android.net.Uri
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.util.Locale
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Provider
import live.bookworms.app.data.Providers
import live.bookworms.app.data.Session
import live.bookworms.app.data.SignInMethod
import live.bookworms.rules.SignInWords
import live.bookworms.rules.SignInWords.Action

sealed interface Step {
    data object Email : Step
    data class Password(val address: String) : Step
    data class Code(val address: String) : Step
}

data class SignInState(
    val step: Step = Step.Email,
    val working: Boolean = false,
    val error: String? = null,
    val providers: Providers = Providers(),
    /** The service ended the last sign-in, so the screen says why it's here. */
    val wasEnded: Boolean = false,
    /** Signed in by a code, without a password: offer to add one. */
    val offersPassword: Boolean = false,
    val passwordError: String? = null,
)

/**
 * Signing in, address first: then a password if the account has one, otherwise a 6-digit code,
 * which also makes new accounts. The same steps and words as SignInView on the iPhone.
 *
 * [kept] outlives the app being closed by the phone, so the code step is still there after you
 * fetched the code from your mail. Passwords and codes are never put in it.
 */
class AuthModel(private val backend: Backend, private val kept: SavedStateHandle = SavedStateHandle()) : ViewModel() {
    private val shown = MutableStateFlow(SignInState(step = keptStep()))
    val state: StateFlow<SignInState> = shown.asStateFlow()

    val email = TextFieldState(kept.get<String>(ADDRESS).orEmpty())
    val password = TextFieldState()
    val code = TextFieldState()
    val newPassword = TextFieldState()

    private var askingProviders: Job? = null
    private var knowsProviders = false
    private var wasSignedIn = false

    init {
        loadProviders()
        viewModelScope.launch {
            backend.session.collect { session ->
                when (session) {
                    is Session.SignedIn -> {
                        wasSignedIn = true
                        password.clearText()
                        code.clearText()
                        shown.update { it.copy(wasEnded = false) }
                    }
                    is Session.SignedOut -> {
                        if (wasSignedIn) forget()
                        wasSignedIn = false
                        shown.update { it.copy(wasEnded = session.ended) }
                    }
                    Session.Loading -> {}
                }
            }
        }
    }

    // The first step

    val canContinue: Boolean get() = !shown.value.working && "@" in email.text

    fun continueWithEmail() {
        if (!canContinue) return
        val address = email.text.trim().toString().lowercase(Locale.ROOT)
        // The website's check, so a typo is called a typo and never reaches the service.
        if (!SignInWords.isValidEmail(address)) return shown.update { it.copy(error = SignInWords.BAD_EMAIL) }
        run(Action.SendCode) {
            when (lookUp(address)) {
                SignInMethod.Password -> go(Step.Password(address))
                SignInMethod.Code -> {
                    backend.sendCode(address)
                    go(Step.Code(address))
                }
            }
        }
    }

    /**
     * Tried twice. After that it says so: guessing "code" would email one to people who have a
     * password.
     */
    private suspend fun lookUp(address: String): SignInMethod = try {
        backend.signInMethod(address)
    } catch (_: BackendError) {
        try {
            backend.signInMethod(address)
        } catch (_: BackendError) {
            throw Said(LOOKUP_FAILED)
        }
    }

    fun changeEmail() {
        if (shown.value.working) return
        password.clearText()
        code.clearText()
        go(Step.Email)
        shown.update { it.copy(error = null) }
    }

    // A password

    val canSignIn: Boolean get() = !shown.value.working && password.text.isNotEmpty()

    fun signIn() {
        val step = shown.value.step as? Step.Password ?: return
        if (!canSignIn) return
        run(Action.Password, failed = { password.clearText() }) { backend.signIn(step.address, password.text.toString()) }
    }

    // A code

    val canVerify: Boolean get() = !shown.value.working && code.text.length == CODE_LENGTH

    /** After every change to the box: digits only, six at most, and the last one sends them. */
    fun codeTyped() {
        val digits = code.text.filter { it in '0'..'9' }.take(CODE_LENGTH).toString()
        if (!code.text.contentEquals(digits)) code.setTextAndPlaceCursorAtEnd(digits)
        verify()
    }

    fun verify() {
        val step = shown.value.step as? Step.Code ?: return
        if (!canVerify) return
        run(Action.VerifyCode, failed = { code.clearText() }) {
            backend.verify(step.address, code.text.toString())
            val session = withTimeoutOrNull(5.seconds) { backend.session.first { it is Session.SignedIn } } as? Session.SignedIn
            shown.update { it.copy(offersPassword = session?.hasPassword == false) }
        }
    }

    /** A first or a new code, to the address of the step you're on. */
    fun sendCode() {
        val address = when (val step = shown.value.step) {
            Step.Email -> return
            is Step.Password -> step.address
            is Step.Code -> step.address
        }
        run(Action.SendCode) {
            backend.sendCode(address)
            code.clearText()
            go(Step.Code(address))
        }
    }

    // Google and Apple

    /** Asked again when the screen comes back, until it's known: their buttons need it. */
    fun loadProviders() {
        if (knowsProviders || askingProviders?.isActive == true) return
        askingProviders = viewModelScope.launch {
            try {
                val providers = backend.providers()
                knowsProviders = true
                shown.update { it.copy(providers = providers) }
            } catch (_: BackendError) {
                // An email address always works.
            }
        }
    }

    fun open(provider: Provider) = run(Action.Other) { backend.openProvider(provider) }

    /** The browser came back to the app with this. It comes once, so it waits its turn. */
    fun returned(link: Uri) {
        viewModelScope.launch {
            shown.first { !it.working }
            run(Action.Other) { backend.returned(link) }
        }
    }

    // Adding a password

    val canSavePassword: Boolean get() = !shown.value.working && newPassword.text.length >= MIN_PASSWORD

    fun savePassword() {
        if (!canSavePassword) return
        shown.update { it.copy(working = true, passwordError = null) }
        viewModelScope.launch {
            try {
                val wrong = backend.keepPassword(newPassword.text.toString())
                if (wrong == null) notNow() else shown.update { it.copy(passwordError = wrong) }
            } finally {
                shown.update { it.copy(working = false) }
            }
        }
    }

    fun notNow() {
        newPassword.clearText()
        shown.update { it.copy(offersPassword = false, passwordError = null) }
    }

    // Around them

    /** A message that is already in the app's own words. */
    private class Said(val words: String) : Exception(words)

    private fun run(action: Action, failed: () -> Unit = {}, work: suspend () -> Unit) {
        if (shown.value.working) return
        shown.update { it.copy(working = true, error = null) }
        viewModelScope.launch {
            try {
                work()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Said) {
                shown.update { it.copy(error = e.words) }
                failed()
            } catch (e: BackendError) {
                shown.update { it.copy(error = words(e, action)) }
                failed()
            } finally {
                shown.update { it.copy(working = false) }
            }
        }
    }

    private fun words(e: BackendError, action: Action): String =
        if (e.code == BackendError.CANCELED) SignInWords.CANCELED else SignInWords.message(e.status, e.code, e.message.orEmpty(), action)

    private fun go(step: Step) {
        kept[STEP] = when (step) {
            Step.Email -> null
            is Step.Password -> "password"
            is Step.Code -> "code"
        }
        kept[ADDRESS] = when (step) {
            Step.Email -> null
            is Step.Password -> step.address
            is Step.Code -> step.address
        }
        shown.update { it.copy(step = step) }
    }

    private fun keptStep(): Step {
        val address = kept.get<String>(ADDRESS) ?: return Step.Email
        return if (kept.get<String>(STEP) == "code") Step.Code(address) else Step.Password(address)
    }

    /** Signed out: nothing of the last person stays in the boxes. */
    private fun forget() {
        email.clearText()
        password.clearText()
        code.clearText()
        newPassword.clearText()
        go(Step.Email)
        shown.update { SignInState(providers = it.providers) }
        loadProviders()
    }

    companion object {
        const val CODE_LENGTH = 6
        const val MIN_PASSWORD = 8
        private const val LOOKUP_FAILED = "Couldn't check that email. Try again in a moment."
        private const val STEP = "step"
        private const val ADDRESS = "address"
    }
}

/** Null once your account has it, or had the same one before. Else what's wrong with it. */
internal suspend fun Backend.keepPassword(password: String): String? = try {
    setPassword(password)
    null
} catch (e: BackendError) {
    when (e.code) {
        BackendError.SAME_PASSWORD -> null
        BackendError.WEAK_PASSWORD -> "Pick a less common password."
        else -> SignInWords.message(e.status, e.code, e.message.orEmpty(), Action.Other)
    }
}
