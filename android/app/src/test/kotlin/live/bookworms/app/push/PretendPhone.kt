package live.bookworms.app.push

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import java.io.IOException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import live.bookworms.app.data.FakeBackend

/** Google's side of it, for tests. */
internal class PretendLine(override var reach: Reach = Reach.Yes) : PushLine {
    var number = "phone_one-0123456789"
    val asked = mutableListOf<String>()

    /** Runs before Google answers. Throw here to fail it, or wait here to hold it up. */
    var before: suspend (question: String) -> Unit = {}

    override suspend fun address(): String {
        asked += "address"
        before("address")
        return number
    }

    override suspend fun hangUp() {
        asked += "hangUp"
        before("hangUp")
    }

    fun offline() {
        before = { throw IOException("offline") }
    }
}

/** What Android says, as on 13 and up, where it has to be asked. */
internal class PretendSays(override var allows: Boolean = false, override val mustAsk: Boolean = true) : PhoneSays

/** Alerts that stand at [state], for what's drawn around them. */
internal fun pretendAlerts(service: FakeBackend, state: AlertState, says: PretendSays = PretendSays()): Alerts {
    val context = ApplicationProvider.getApplicationContext<Context>()
    val line = PretendLine(when (state) { AlertState.Nowhere -> Reach.Nowhere; AlertState.NoGoogle -> Reach.NoGoogle; else -> Reach.Yes })
    return Alerts(line, says, context.getSharedPreferences("alerts", Context.MODE_PRIVATE), { service }, CoroutineScope(Dispatchers.Main), "0.1 (1)", AlertTray(context)).apply {
        says.allows = state == AlertState.On
        if (state == AlertState.Off) answered(false)
        look()
        check(this.state.value == state)
    }
}
