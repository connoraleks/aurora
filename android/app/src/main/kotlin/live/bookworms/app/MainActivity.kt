package live.bookworms.app

import android.content.Intent
import android.os.Bundle
import android.view.View
import android.view.ViewTreeObserver
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.lifecycle.createSavedStateHandle
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import live.bookworms.app.auth.AuthModel
import live.bookworms.app.shell.AppModel
import live.bookworms.app.shell.Phase

class MainActivity : ComponentActivity() {
    private val app get() = application as BookWorms
    private val auth: AuthModel by viewModels {
        viewModelFactory { initializer { AuthModel(app.backend, createSavedStateHandle()) } }
    }
    private val model: AppModel by viewModels {
        viewModelFactory { initializer { AppModel(app.backend, app.themes, app.copies, createSavedStateHandle(), app::forgetPictures, app::tell) } }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // A turned phone and Recents both start with the intent that was already followed.
        val old = savedInstanceState != null || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (!old) follow(intent)
        setContent { BookWormsApp(app, model, auth) }
        holdSplash()
    }

    /** The phone's opening screen stays until the app knows what to show, so nothing flashes past. */
    private fun holdSplash() {
        val page = findViewById<View>(android.R.id.content)
        page.viewTreeObserver.addOnPreDrawListener(object : ViewTreeObserver.OnPreDrawListener {
            override fun onPreDraw(): Boolean {
                if (model.phase.value == Phase.Loading) return false
                page.viewTreeObserver.removeOnPreDrawListener(this)
                return true
            }
        })
    }

    public override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        follow(intent)
    }

    override fun onStart() {
        super.onStart()
        app.browser.over(this)
        app.usage.reopened()
    }

    override fun onDestroy() {
        if (isFinishing) app.browser.over(null)
        super.onDestroy()
    }

    /** The browser comes back with a link to aurora://auth-callback. */
    private fun follow(intent: Intent) {
        intent.data?.let(auth::returned)
    }
}
