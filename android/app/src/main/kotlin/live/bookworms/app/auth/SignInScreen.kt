package live.bookworms.app.auth

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalAutofillManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.withLink
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.R
import live.bookworms.app.data.Provider
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Wordmark
import live.bookworms.app.design.page
import live.bookworms.rules.Mode

/** The address is also what a saved sign-in is kept under. */
internal val AddressContent = ContentType.Username + ContentType.EmailAddress

/** Email first, then a password or a 6-digit code: SignInView on the iPhone, word for word. */
@Composable
fun SignInScreen(model: AuthModel) {
    val state by model.state.collectAsStateWithLifecycle()
    LifecycleResumeEffect(model) {
        model.loadProviders()
        onPauseOrDispose {}
    }
    Box(Modifier.page(), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.fillMaxSize().safeDrawingPadding().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 44.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(Modifier.widthIn(max = 440.dp).fillMaxWidth()) {
                Wordmark()
                AnimatedContent(state.step, transitionSpec = { fadeIn(tween(200)) togetherWith fadeOut(tween(120)) }, label = "step") { step ->
                    Column(Modifier.padding(top = 28.dp)) {
                        when (step) {
                            Step.Email -> EmailStep(model, state)
                            is Step.Password -> PasswordStep(model, state, step.address)
                            is Step.Code -> CodeStep(model, state, step.address)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ColumnScope.EmailStep(model: AuthModel, state: SignInState) {
    Title("Welcome in")
    Text(
        if (state.wasEnded) "You were signed out. Sign in again to go on." else "Sign in or create an account.",
        Modifier.padding(top = 8.dp), color = Theme.colors.inkMuted,
    )
    Column(Modifier.padding(top = 26.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        ProviderButtons(model, state)
        GlassField(
            model.email, "Email",
            Modifier.semantics { contentType = AddressContent },
            keyboard = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Email, imeAction = ImeAction.Next),
            onSubmit = model::continueWithEmail,
        )
        PillButton("Continue", model::continueWithEmail, Modifier.fillMaxWidth(), enabled = model.canContinue, working = state.working)
        Error(state.error)
        Terms()
    }
}

@Composable
private fun ProviderButtons(model: AuthModel, state: SignInState) {
    val providers = state.providers
    if (!providers.apple && !providers.google) return
    if (providers.apple) {
        val night = Theme.colors.mode == Mode.Night
        val ink = if (night) Color.Black else Color.White
        PillButton(
            "Continue with Apple", { model.open(Provider.Apple) }, Modifier.fillMaxWidth(), enabled = !state.working,
            fill = if (night) Color.White else Color.Black, ink = ink,
        ) { Icon(painterResource(R.drawable.apple), null, tint = ink) }
    }
    if (providers.google) {
        PillButton("Continue with Google", { model.open(Provider.Google) }, Modifier.fillMaxWidth(), PillKind.Secondary, enabled = !state.working) {
            Icon(painterResource(R.drawable.google), null, tint = Color.Unspecified)
        }
    }
    Row(Modifier.padding(vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        val line = Modifier.weight(1f).height(1.dp).background(Theme.colors.line)
        Box(line)
        Text("or", color = Theme.colors.inkFaint, style = Theme.footnote)
        Box(line)
    }
}

@Composable
private fun PasswordStep(model: AuthModel, state: SignInState, address: String) {
    val autofill = LocalAutofillManager.current
    fun signIn() {
        // The phone offers to keep a password that was typed.
        autofill?.commit()
        model.signIn()
    }
    Title("Welcome back")
    Address(model, address)
    Column(Modifier.padding(top = 10.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        GlassField(
            model.password, "Password",
            Modifier.takesFocus().semantics { contentType = ContentType.Password }, secret = true,
            keyboard = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Password, imeAction = ImeAction.Go),
            onSubmit = ::signIn,
        )
        PillButton("Sign in", ::signIn, Modifier.fillMaxWidth(), enabled = model.canSignIn, working = state.working)
        Error(state.error)
        TextButton("Forgot it? Email me a code", model::sendCode, enabled = !state.working)
    }
}

@Composable
private fun CodeStep(model: AuthModel, state: SignInState, address: String) {
    Title("Check your email")
    Text("We sent a 6-digit code to $address.", Modifier.padding(top = 8.dp), color = Theme.colors.inkMuted)
    ChangeButton(model)
    Column(Modifier.padding(top = 10.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        GlassField(
            model.code, "123456",
            Modifier.takesFocus().semantics { contentType = ContentType.SmsOtpCode }, name = "6-digit code",
            style = Theme.body.copy(fontSize = 22.sp, lineHeight = 26.sp, fontFamily = FontFamily.Monospace),
            keyboard = KeyboardOptions(keyboardType = KeyboardType.NumberPassword, imeAction = ImeAction.Go),
            onChange = model::codeTyped, onSubmit = model::verify,
        )
        PillButton("Continue", model::verify, Modifier.fillMaxWidth(), enabled = model.canVerify, working = state.working)
        Error(state.error)
        TextButton("Send a new code", model::sendCode, enabled = !state.working)
    }
}

@Composable
private fun Title(words: String) = Text(words, Modifier.semantics { heading() }, style = Theme.display(36))

@Composable
private fun Address(model: AuthModel, address: String) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), itemVerticalAlignment = Alignment.CenterVertically) {
        Text(address, color = Theme.colors.inkMuted)
        ChangeButton(model)
    }
}

@Composable
private fun ChangeButton(model: AuthModel) =
    TextButton("Change", model::changeEmail, color = Theme.colors.ink, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))

/** Said out loud as it appears, and brought out from under the keyboard. */
@Composable
internal fun Error(words: String?) {
    if (words == null) return
    val place = remember { BringIntoViewRequester() }
    LaunchedEffect(words) { place.bringIntoView() }
    Text(words, Modifier.bringIntoViewRequester(place).semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.danger, style = Theme.callout)
}

/** The box the step is about takes the cursor, and the keyboard with it. */
@Composable
internal fun Modifier.takesFocus(): Modifier {
    val focus = remember { FocusRequester() }
    LaunchedEffect(focus) { focus.requestFocus() }
    return focusRequester(focus)
}

/** Agreed to before anybody posts anything, as on the iPhone and the website. */
@Composable
private fun Terms() {
    val link = TextLinkStyles(SpanStyle(color = Theme.colors.ink, fontWeight = FontWeight.Medium))
    Text(
        buildAnnotatedString {
            append("By continuing you agree to the ")
            withLink(LinkAnnotation.Url("https://bookworms.live/terms", link)) { append("Terms of Use") }
            append(" and ")
            withLink(LinkAnnotation.Url("https://bookworms.live/privacy", link)) { append("Privacy Policy") }
            append(". No abusive or objectionable content.")
        },
        color = Theme.colors.inkMuted, style = Theme.footnote,
    )
}
