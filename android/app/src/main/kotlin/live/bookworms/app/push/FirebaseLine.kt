package live.bookworms.app.push

import android.content.Context
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailabilityLight
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.installations.FirebaseInstallations
import com.google.firebase.messaging.FirebaseMessaging
import java.io.IOException
import java.util.concurrent.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.tasks.await

/**
 * Firebase Cloud Messaging, and nothing else of Firebase. It only starts once an address is asked
 * for. The four values name the project, and are in every copy of an app that has push: none is a
 * secret, and none is in this repository.
 */
class FirebaseLine(private val app: Context, private val project: String, private val id: String, private val key: String, private val sender: String) : PushLine {
    override val reach: Reach
        get() = when {
            listOf(project, id, key, sender).any(String::isBlank) -> Reach.Nowhere
            GoogleApiAvailabilityLight.getInstance().isGooglePlayServicesAvailable(app) in MISSING -> Reach.NoGoogle
            else -> Reach.Yes
        }

    override suspend fun address(): String = atGoogle {
        FirebaseMessaging.getInstance().register().await()
        FirebaseInstallations.getInstance().id.await()
    }

    override suspend fun hangUp() = atGoogle {
        FirebaseMessaging.getInstance().unregister().await()
        Unit
    }

    /** What goes wrong there comes as all kinds of exceptions, and some of them while it starts. */
    private suspend fun <T> atGoogle(work: suspend () -> T): T {
        if (reach != Reach.Yes) throw IOException("no push here")
        return try {
            start()
            work()
        } catch (error: Exception) {
            if (error is CancellationException) currentCoroutineContext().ensureActive()
            throw IOException("Google didn't answer", error)
        }
    }

    private fun start() {
        if (FirebaseApp.getApps(app).isNotEmpty()) return
        FirebaseApp.initializeApp(app, FirebaseOptions.Builder().setProjectId(project).setApplicationId(id).setApiKey(key).setGcmSenderId(sender).build())
    }

    private companion object {
        val MISSING = setOf(ConnectionResult.SERVICE_MISSING, ConnectionResult.SERVICE_INVALID, ConnectionResult.SERVICE_DISABLED)
    }
}
