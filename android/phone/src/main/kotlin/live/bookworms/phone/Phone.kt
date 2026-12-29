package live.bookworms.phone

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.os.SystemClock
import android.util.Log
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.Direction
import androidx.test.uiautomator.StaleObjectException
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import java.io.File
import java.net.URL
import org.junit.rules.TestWatcher
import org.junit.runner.Description

/** The app under test, as somebody holding the phone has it. It is found by what TalkBack would say. */
class Phone {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    val device: UiDevice = UiDevice.getInstance(instrumentation)

    fun shell(command: String): String = device.executeShellCommand(command).trim()

    fun open() {
        val context = instrumentation.context
        val start = checkNotNull(context.packageManager.getLaunchIntentForPackage(APP)) { "The app isn't on the phone." }
        context.startActivity(start.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        until("the app never opened") { device.hasObject(By.pkg(APP).depth(0)) }
    }

    /** Leaves the app, and closes it as Android does when it needs the room. What was open is remembered. */
    fun closeInBackground() {
        device.pressHome()
        until("the app never left the screen") { !device.hasObject(By.pkg(APP).depth(0)) }
        until("the app is still running") {
            shell("am kill $APP")
            shell("pidof $APP").isEmpty()
        }
    }

    /** Whatever the test before left behind: signed in, open, asked something. */
    fun startOver() {
        airplaneMode(false)
        shell("pm clear $APP")
    }

    fun airplaneMode(on: Boolean) {
        shell("cmd connectivity airplane-mode ${if (on) "enable" else "disable"}")
    }

    /** Whether the phone can reach the computer the Supabase is on. */
    fun connected(): Boolean = runCatching { URL("http://${Tunnel.COMPUTER}:$SUPABASE/auth/v1/health").openConnection().apply { connectTimeout = 1000 }.connect() }.isSuccess

    // What is on the screen

    fun sees(what: BySelector, within: Long = 15_000): UiObject2 {
        var found: UiObject2? = null
        until("never saw $what", within) { device.findObject(what).also { found = it } != null }
        return found!!
    }

    fun sees(words: String) = sees(By.text(words))

    fun doesNotSee(what: BySelector) = until("$what is still there") { !device.hasObject(what) }

    /** Finds it further down the page, or up, when it isn't on the screen. */
    fun reaches(what: BySelector): UiObject2 {
        val end = SystemClock.uptimeMillis() + 30_000
        var way = Direction.DOWN
        while (SystemClock.uptimeMillis() < end) {
            device.findObject(what)?.let { return it }
            try {
                val page = device.findObject(By.pkg(APP).scrollable(true))
                if (page != null && !page.scroll(way, 0.4f)) way = Direction.reverse(way)
            } catch (_: StaleObjectException) {
                // The page changed under the finger.
            }
            SystemClock.sleep(200)
        }
        throw AssertionError("never reached $what")
    }

    /** A button or tab that says this and can be pressed. */
    fun button(words: String): BySelector = By.text(words).hasAncestor(By.clickable(true).enabled(true))

    fun tap(what: BySelector) = trying { reaches(what).click() }

    fun tap(words: String) = tap(button(words))

    /** The box with this name. */
    fun fill(name: String, words: String) = trying { reaches(By.clazz("android.widget.EditText").enabled(true).hasDescendant(By.text(name))).text = words }

    /** What was found can be drawn anew before it is used. */
    private fun trying(work: () -> Unit) {
        repeat(3) {
            try {
                return work()
            } catch (_: StaleObjectException) {
                SystemClock.sleep(200)
            }
        }
        work()
    }

    fun until(problem: String, within: Long = 15_000, done: () -> Boolean) {
        val end = SystemClock.uptimeMillis() + within
        while (!done()) {
            if (SystemClock.uptimeMillis() > end) throw AssertionError(problem)
            SystemClock.sleep(150)
        }
    }

    /** The page's own color, beside everything that stands on it. */
    fun pageColor(): Int {
        val screen: Bitmap = instrumentation.uiAutomation.takeScreenshot()
        return screen.copy(Bitmap.Config.ARGB_8888, false).getPixel(6, screen.height / 2)
    }

    // What the app keeps

    /** Every file the app has, under its own folder. */
    fun files(): List<String> = shell("run-as $APP find . -type f").lines().filter { it.isNotBlank() }

    /** Those with this in them. */
    fun filesWith(words: String): List<String> = shell("run-as $APP grep -rlF $words .").lines().filter { it.isNotBlank() }

    companion object {
        const val APP = "live.bookworms.app"
        const val SUPABASE = 54321
        const val MAILPIT = 54324
    }
}

fun isBluish(color: Int) = Color.blue(color) > Color.red(color) + 8

/** A picture of the screen and what was on it, for a test that failed. Gradle brings them to the computer. */
class KeepsPictures(private val phone: Phone) : TestWatcher() {
    override fun failed(e: Throwable, description: Description) {
        val folder = File(InstrumentationRegistry.getArguments().getString("additionalTestOutputDir") ?: return)
        runCatching {
            folder.mkdirs()
            phone.device.takeScreenshot(folder.resolve("${description.methodName}.png"))
            phone.device.dumpWindowHierarchy(folder.resolve("${description.methodName}.xml"))
        }.onFailure { Log.w("phone", "No picture", it) }
    }
}
