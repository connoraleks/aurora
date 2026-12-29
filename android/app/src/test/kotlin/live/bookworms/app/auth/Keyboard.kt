package live.bookworms.app.auth

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.junit4.AndroidComposeTestRule
import androidx.core.graphics.Insets
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat

/** Tells the screen that a keyboard this many dp high is up. */
internal fun AndroidComposeTestRule<*, out ComponentActivity>.keyboard(height: Int) = runOnUiThread {
    val pixels = (height * activity.resources.displayMetrics.density).toInt()
    val insets = WindowInsetsCompat.Builder().setInsets(WindowInsetsCompat.Type.ime(), Insets.of(0, 0, 0, pixels)).setVisible(WindowInsetsCompat.Type.ime(), true).build()
    ViewCompat.dispatchApplyWindowInsets(activity.window.decorView, insets)
}
