package live.bookworms.app

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.lifecycle.createSavedStateHandle
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import live.bookworms.app.auth.AuthModel

class MainActivity : ComponentActivity() {
    private val app get() = application as BookWorms
    private val auth: AuthModel by viewModels {
        viewModelFactory { initializer { AuthModel(app.backend, createSavedStateHandle()) } }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // A turned phone and Recents both start with the intent that was already followed.
        val old = savedInstanceState != null || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (!old) follow(intent)
        setContent { BookWormsApp(app.backend, auth) }
    }

    public override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        follow(intent)
    }

    override fun onStart() {
        super.onStart()
        app.browser.over(this)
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
