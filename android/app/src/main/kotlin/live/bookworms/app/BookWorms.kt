package live.bookworms.app

import android.app.Activity
import android.app.Application
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import androidx.browser.customtabs.CustomTabsIntent
import coil3.SingletonImageLoader
import java.lang.ref.WeakReference
import java.time.Instant
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.withContext
import live.bookworms.app.auth.PhoneKeys
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.Session
import live.bookworms.app.data.SupabaseBackend
import live.bookworms.app.design.AppThemeStore
import live.bookworms.app.news.ThisPhone
import live.bookworms.app.push.AlertTray
import live.bookworms.app.push.Alerts
import live.bookworms.app.push.FirebaseLine
import live.bookworms.app.push.PushLine
import live.bookworms.app.push.ThisPhoneSays
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.usage.CrashReports
import live.bookworms.app.usage.NoPost
import live.bookworms.app.usage.PhoneFacts
import live.bookworms.app.usage.UsageStats
import live.bookworms.app.usage.WebPost

/** The app while it runs: one connection to the service for every screen. */
open class BookWorms : Application() {
    val browser = Browser(this)
    private var connected: Backend? = null
    val backend: Backend get() = connected ?: connect().also { connected = it }

    /** What was last loaded, and the look the app wears. Both are the signed-in account's. */
    val copies by lazy { SavedCopies(noBackupFilesDir.resolve("copies")) }
    val themes by lazy { AppThemeStore(backend, copies) }

    /** This copy of the app, and what the phone was told about newer ones. */
    val phone by lazy {
        val source = BuildConfig.SOURCE_DATE.toLongOrNull()
        ThisPhone(SavedCopies(noBackupFilesDir.resolve("phone")), BuildConfig.VERSION_NAME.takeIf { source != null }, source?.let(Instant::ofEpochSecond))
    }

    private val reports = CrashReports.environment(BuildConfig.DEBUG, BuildConfig.REPORTS, BuildConfig.SOURCE_DATE)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val phoneFacts by lazy { PhoneFacts(this) }
    private val told by lazy { getSharedPreferences("usage", MODE_PRIVATE) }
    private val post = if (reports == null) NoPost else WebPost

    /** Says when the app broke, unless you switched that off. */
    val crashes by lazy {
        CrashReports(noBackupFilesDir.resolve("reports"), told, post, scope, phoneFacts.facts, phoneFacts.arch, reports, phoneFacts::ends, phoneFacts::note)
    }

    /** Counts what's used, by the same switch. */
    val usage by lazy {
        UsageStats(
            told, post, scope, phoneFacts.facts, { phoneFacts.looks(themes.shown.value.look.theme) }, test = reports != "production",
            ask = { try { backend.settings()?.shareUsageStats ?: true } catch (_: BackendError) { null } }, follows = crashes,
        )
    }

    /** Whether alerts come to this phone, and for whom. */
    val alerts by lazy {
        Alerts(pushLine(), ThisPhoneSays(this), getSharedPreferences("alerts", MODE_PRIVATE), { backend }, scope, "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})", AlertTray(this))
    }

    override fun onCreate() {
        super.onCreate()
        crashes.start()
    }

    /** Who is in now, or null. */
    fun tell(session: Session.SignedIn?) = if (session == null) usage.left() else usage.entered(session.userId, session.since)

    /** Covers and faces the app has shown, in memory and on the phone, and the pictures made to be shared. */
    suspend fun forgetPictures() {
        PictureFiles(this).clear()
        withContext(Dispatchers.IO) {
            SingletonImageLoader.get(this@BookWorms).run {
                memoryCache?.clear()
                diskCache?.clear()
            }
        }
    }

    protected open fun pushLine(): PushLine =
        FirebaseLine(this, BuildConfig.FIREBASE_PROJECT, BuildConfig.FIREBASE_APP, BuildConfig.FIREBASE_KEY, BuildConfig.FIREBASE_SENDER)

    protected open fun connect(): Backend = SupabaseBackend(
        url = BuildConfig.SUPABASE_URL, key = BuildConfig.SUPABASE_KEY,
        folder = noBackupFilesDir.resolve("sign-in"), keys = PhoneKeys(), open = browser::open, fault = crashes::fault,
    )

    protected fun forgetBackend() {
        connected = null
    }
}

/** Opens a page in the phone's browser, over the screen that is showing. */
class Browser(private val app: Application) {
    private var screen = WeakReference<Activity>(null)

    /** The screen in front. The page then belongs to it, and closes when the app comes back. */
    fun over(activity: Activity?) {
        screen = WeakReference(activity)
    }

    fun open(address: String) {
        val tab = CustomTabsIntent.Builder().setShowTitle(true).build()
        val front = screen.get()
        if (front == null) tab.intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            tab.launchUrl(front ?: app, Uri.parse(address))
        } catch (_: ActivityNotFoundException) {
            throw BackendError(200, "no_browser", "This phone has no browser")
        }
    }
}
