package live.bookworms.app.push

import android.content.SharedPreferences
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.core.content.edit
import java.io.IOException
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.NotificationsBackend
import live.bookworms.rules.Alert
import live.bookworms.rules.PushAsk

/** This phone's alerts, or null where there are none to ask about: a test, or a picture. */
val LocalAlerts = staticCompositionLocalOf<Alerts?> { null }

/** What Android's own settings say. */
interface PhoneSays {
    /** The app may show notifications. */
    val allows: Boolean

    /** Android itself has to be asked first, from 13 on. */
    val mustAsk: Boolean
}

enum class AlertState {
    /** This copy of the app has no push. */
    Nowhere,
    NoGoogle,

    /** Neither the reader nor Android has answered. */
    NotAsked,

    /** They said no, or switched it off. Only Android's settings bring it back. */
    Off,
    On,
}

/**
 * Whether alerts come to this phone, and for whom. It asks nobody anything before the reader said
 * yes, keeps the phone on the list of whoever is signed in and on nobody else's, and remembers
 * what was answered.
 *
 * What goes to Google and to the database goes one after another, and does what's wanted by the
 * time its turn comes. What fails is tried again on the next return to the app.
 */
class Alerts(
    private val line: PushLine,
    private val phone: PhoneSays,
    private val told: SharedPreferences,
    private val backend: () -> NotificationsBackend,
    private val scope: CoroutineScope,
    private val version: String,
    private val tray: AlertTray,
    private val clock: () -> Instant = Instant::now,
    private val zone: () -> ZoneId = ZoneId::systemDefault,
) {
    private val now = MutableStateFlow(stands())
    val state: StateFlow<AlertState> = now.asStateFlow()

    private val card = MutableStateFlow(remembered())
    val ask: StateFlow<PushAsk> = card.asStateFlow()

    private val came = MutableSharedFlow<Alert>(extraBufferCapacity = 8)

    /** What just arrived for whoever is in. */
    val news: SharedFlow<Alert> = came.asSharedFlow()

    private val turn = Mutex()

    // Google's side brings its alerts on a thread of its own.
    @Volatile private var reader: String? = null
    @Volatile private var inFront: String? = null

    /** The address on its way to the database. It can be there though nobody said so. */
    private var trying: String? = null

    /** On the list since this start, so a return doesn't say it again. */
    private var said: Pair<String, String>? = null

    /** Android has a question of its own about this. */
    val mustAsk: Boolean get() = phone.mustAsk

    /** Whose alerts this phone gets, and under which address. Also when the app was only woken up for one. */
    fun whose(): Pair<String, String>? = listed()

    // Asking

    fun asks(at: PushAsk.Place): Boolean = now.value == AlertState.NotAsked && card.value.shows(at, clock(), zone())
    fun seen(at: PushAsk.Place) = remember(card.value.seen(at, clock(), zone()))
    fun notNow() = remember(card.value.notNow(clock()))

    /** What they told Android, or the app where Android doesn't ask. Closing its question is a no too. */
    fun answered(yes: Boolean) {
        told.edit { putBoolean(ANSWER, yes) }
        look()
    }

    // Coming and going

    /** On every return to the app: it can be switched on or off in Android's settings. */
    fun look() {
        now.value = stands()
        settle()
    }

    fun entered(userId: String) {
        reader = userId
        if (listed().let { it != null && it.first != userId }) forget()
        look()
    }

    /** Before signing out, while the database still listens: this phone off their list. It doesn't hold them up for long. */
    suspend fun leaving() {
        reader = null
        withTimeoutOrNull(PATIENCE) {
            turn.withLock {
                for (address in setOfNotNull(listed()?.second, trying)) quietly { backend().unregisterPhone(address) }
            }
        }
        forget()
    }

    /** Nobody is in anymore, however that came. Google is told when the database couldn't be: what's sent here then comes back as gone. */
    fun left() {
        reader = null
        forget()
        settle()
    }

    /** Google named this phone. It's the one it has, or it's another and Google is asked again. */
    fun moved(address: String) {
        if (address == listed()?.second || address == trying) return
        said = null
        settle()
    }

    /** Google brought something. It's only shown to whom it's for. */
    fun arrived(data: Map<String, String>) {
        val (who, address) = whose() ?: run {
            // It can still come for somebody who left while the phone was offline. Google then says that it's gone.
            told.edit { putBoolean(HANG_UP, true) }
            return settle()
        }
        val alert = Alert.of(data, who, address) ?: return
        if (phone.allows && (inFront == null || alert.conversation != inFront)) tray.show(alert, who)
        // They signed out in this very moment, and what was in the shade before is already gone.
        if (whose()?.first != who) return tray.clear()
        came.tryEmit(alert)
    }

    /** This chat is the page in front of them: what's said in it needs no alert. */
    fun opens(conversation: String) {
        inFront = conversation
        tray.readChat(conversation)
    }

    fun closes(conversation: String) {
        if (inFront == conversation) inFront = null
    }

    /** Read in the app, and when. */
    fun read(news: Map<String, Instant>) = tray.read(news)
    fun readAll() = tray.readAll()

    private fun settle() {
        scope.launch { turn.withLock { quietly { catchUp() } } }
    }

    /** Until what is, is what's wanted. Stops at the first thing that fails. */
    private suspend fun catchUp() {
        while (true) {
            val who = reader
            val list = listed()
            if (who == null || now.value != AlertState.On) {
                if (who != null && list != null) {
                    backend().unregisterPhone(list.second)
                    forget()
                }
                if (told.getBoolean(HANG_UP, false)) {
                    line.hangUp()
                    told.edit { remove(HANG_UP) }
                }
                if (who == reader) return else continue
            }
            if (said?.first == who) return
            val address = line.address()
            if (who != reader) continue
            trying = address
            backend().registerPhone(address, version)
            // They left meanwhile, or somebody else came. Whoever is in next takes the address over.
            if (who != reader) {
                told.edit { putBoolean(HANG_UP, true) }
                continue
            }
            val before = listed()?.second
            told.edit {
                putString(READER, who)
                putString(ADDRESS, address)
                remove(HANG_UP)
            }
            said = who to address
            trying = null
            if (before != null && before != address) backend().unregisterPhone(before)
        }
    }

    private suspend fun quietly(work: suspend () -> Unit) {
        try {
            work()
        } catch (_: IOException) {
        } catch (_: BackendError) {
        }
    }

    // What the phone remembers

    private fun listed(): Pair<String, String>? {
        return (told.getString(READER, null) ?: return null) to (told.getString(ADDRESS, null) ?: return null)
    }

    /** It's nobody's phone now, and nothing of theirs stays in its shade. */
    private fun forget() {
        val any = listed() != null || trying != null
        said = null
        trying = null
        told.edit {
            remove(READER)
            remove(ADDRESS)
            if (any) putBoolean(HANG_UP, true)
        }
        // Last: what comes in between is then seen to be nobody's.
        tray.clear()
    }

    private fun stands(): AlertState = when (line.reach) {
        Reach.Nowhere -> AlertState.Nowhere
        Reach.NoGoogle -> AlertState.NoGoogle
        Reach.Yes -> {
            val asked = told.contains(ANSWER)
            val on = phone.allows && (phone.mustAsk || told.getBoolean(ANSWER, false))
            // Switched on in Android's settings is an answer too, so off again there isn't a question anymore.
            if (on && !asked) told.edit { putBoolean(ANSWER, true) }
            if (on) tray.channels()
            when {
                on -> AlertState.On
                !asked && (phone.mustAsk || phone.allows) -> AlertState.NotAsked
                else -> AlertState.Off
            }
        }
    }

    private fun remembered(): PushAsk = try {
        told.getString(CARD, null)?.let { Json.decodeFromString<PushAsk>(it) }
    } catch (_: SerializationException) {
        null
    } ?: PushAsk()

    private fun remember(ask: PushAsk) {
        if (ask == card.value) return
        card.value = ask
        told.edit { putString(CARD, Json.encodeToString(ask)) }
    }

    private companion object {
        const val PATIENCE = 3_000L
        const val ANSWER = "answer"
        const val CARD = "card"
        const val READER = "reader"
        const val ADDRESS = "address"
        const val HANG_UP = "hang-up"
    }
}
