package live.bookworms.phone

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Point
import android.graphics.Rect
import android.os.SystemClock
import android.util.Log
import android.view.InputDevice
import android.view.MotionEvent
import android.view.WindowInsets
import android.view.WindowManager
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.Direction
import androidx.test.uiautomator.StaleObjectException
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import java.io.File
import java.net.URL
import java.util.regex.Pattern
import kotlin.math.abs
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

    /** A tap on a link to [path] of the website, in another app. A phone knows by itself which app that goes to, once Google has read the website's assetlinks.json. */
    fun follow(path: String) {
        val said = shell("am start -a android.intent.action.VIEW -c android.intent.category.BROWSABLE -d https://bookworms.live/$path -p $APP")
        check("Error" !in said) { said }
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
        // One network that stays. With both, the phone moves from Wi-Fi to 5G when it likes, and what's being asked is cut off.
        shell("svc wifi disable")
        asInstalled()
    }

    /** Closes the app, and nothing of it is left on the phone. */
    fun asInstalled() {
        shell("pm clear $APP")
    }

    fun airplaneMode(on: Boolean) {
        shell("cmd connectivity airplane-mode ${if (on) "enable" else "disable"}")
    }

    /** Whether the phone can reach the computer the Supabase is on. */
    fun connected(): Boolean = runCatching { URL("http://${Tunnel.COMPUTER}:$SUPABASE/auth/v1/health").openConnection().apply { connectTimeout = 1000 }.connect() }.isSuccess

    // What is on the screen

    /** As it is now. What UiAutomator knows of the screen can be from before something on it changed. */
    fun afresh(): UiDevice = device.also { instrumentation.uiAutomation.clearCache() }

    fun sees(what: BySelector, within: Long = 30_000): UiObject2 {
        var found: UiObject2? = null
        until("never saw $what", within) { afresh().findObject(what).also { found = it } != null }
        return found!!
    }

    fun sees(words: String) = sees(By.text(words))

    fun doesNotSee(what: BySelector) = until("$what is still there") { !afresh().hasObject(what) }

    /** Finds it further down the page, or up, when it isn't on the screen. It looks that way [first]. */
    fun reaches(what: BySelector, first: Direction = Direction.DOWN): UiObject2 {
        val start = SystemClock.uptimeMillis()
        val end = start + 60_000
        var way = first
        var swipes = 0
        // Each way it looks further than the last time, so it comes to both ends of a long page.
        var left = 5
        val onPage = !overPage()
        // On a slow machine four swipes took a minute, so it isn't over before it looked both ways.
        // Where nothing scrolls anymore it never swipes that often, so that has an end too.
        while (SystemClock.uptimeMillis().let { it < end || swipes in 1..<BOTH_WAYS && it < end + 120_000 }) {
            afresh().findObject(what)?.let { return it }
            // What was just opened can still be on its way, and a swipe would carry it past.
            if (SystemClock.uptimeMillis() < start + 1_500) {
                SystemClock.sleep(150)
                continue
            }
            // A slow phone can take a finger that sets off late for one that rests, and opens the menu of what's under it.
            if (onPage && swipes > 0 && overPage()) {
                Log.i("phone", "Closes what the swipe opened")
                device.pressBack()
                SystemClock.sleep(500)
                continue
            }
            try {
                val moved = if (way == Direction.UP) back() else down()
                if (moved) {
                    Log.i("phone", "Swipe ${++swipes}, ${way.name.lowercase()} for $what")
                    // Whether the page moved isn't always told, so it turns around after a few.
                    if (--left == 0) {
                        way = Direction.reverse(way)
                        left = swipes * 2
                    }
                } else if (way == Direction.UP) {
                    // At the top, or nothing scrolls.
                    way = Direction.DOWN
                    left = maxOf(5, swipes * 2)
                }
            } catch (_: StaleObjectException) {
                // The page changed under the finger.
            }
            SystemClock.sleep(300)
        }
        Log.i("phone", "What went by instead: ${passes().joinToString(" | ")}")
        throw AssertionError("never reached $what in $swipes swipes")
    }

    /** Whether what's open is smaller than a page: a menu, or a question. */
    private fun overPage(): Boolean {
        instrumentation.uiAutomation.clearCache()
        val root = instrumentation.uiAutomation.rootInActiveWindow ?: return false
        return root.packageName == APP && Rect().also(root::getBoundsInScreen).width() < device.displayWidth * 9 / 10
    }

    /** What stands on this page from one end to the other, for the log: the thing may be there under another name. */
    private fun passes(): Set<String> = buildSet {
        for (way in listOf(::back, ::down)) for (swipe in 1..8) {
            try {
                addAll(afresh().findObjects(By.pkg(APP).desc(Pattern.compile(".+"))).map { it.contentDescription })
                if (!way()) break
            } catch (_: StaleObjectException) {
                // The page changed meanwhile.
            }
            SystemClock.sleep(300)
        }
    }

    /**
     * A finger takes the page further down, less than a screen at a time. The usual quick swipe sends
     * it gliding past what's in between. False when nothing there scrolls.
     */
    private fun down(): Boolean {
        val page = afresh().findObject(By.pkg(APP).scrollable(true)) ?: return false
        // Away from the edges: a finger that starts at the bottom one leaves the app.
        page.setGestureMarginPercentage(0.2f)
        page.swipe(Direction.UP, 0.9f, SLOWLY)
        return true
    }

    /** The device's own swipe waits for the app at each of its steps, which took a slow phone half a minute. */
    private fun nudge(way: Direction) {
        try {
            afresh().findObject(By.pkg(APP).scrollable(true))?.run {
                setGestureMarginPercentage(0.3f)
                swipe(way, 0.5f, SLOWLY / 2)
            }
        } catch (_: StaleObjectException) {
            // The page changed under the finger.
        }
    }

    /** Back up one screen as TalkBack does it: a finger that comes to the top of a sheet pulls it closed, and this doesn't. False when it can't go further. */
    private fun back(): Boolean {
        val before = layout()
        val moved = node { AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_BACKWARD in it.actionList }?.performAction(AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD) == true
        // It glides there, and the next one would send it on before what's in between was looked at.
        // A slow phone only sets off after a second.
        if (moved) settled(before)
        return moved
    }

    /** To the foot of a long page, as TalkBack goes there. With a finger a slow phone took a minute for it. */
    fun toTheEnd() {
        repeat(MOST_SCREENS) {
            val before = layout()
            val moved = node { AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_FORWARD in it.actionList }?.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD) == true
            if (!moved) return
            settled(before)
        }
    }

    /** Waits until the page is somewhere else than [before] and stands still. */
    private fun settled(before: List<String>) {
        val end = SystemClock.uptimeMillis() + 4_000
        var last = before
        while (SystemClock.uptimeMillis() < end) {
            SystemClock.sleep(150)
            val now = layout()
            if (now == last && now != before) return
            last = now
        }
    }

    /** What stands where. */
    private fun layout(): List<String> = buildList {
        instrumentation.uiAutomation.clearCache() // The window it knows can be the one under the sheet.
        fun note(node: AccessibilityNodeInfo) {
            add("${node.contentDescription ?: node.text} ${Rect().also(node::getBoundsInScreen).toShortString()}")
            for (at in 0 until node.childCount) node.getChild(at)?.let(::note)
        }
        instrumentation.uiAutomation.rootInActiveWindow?.let(::note)
    }

    /** The first on the screen that is [right], as TalkBack comes to it. */
    private fun node(right: (AccessibilityNodeInfo) -> Boolean): AccessibilityNodeInfo? {
        fun look(node: AccessibilityNodeInfo?): AccessibilityNodeInfo? = when {
            node == null -> null
            right(node) -> node
            else -> (0 until node.childCount).firstNotNullOfOrNull { look(node.getChild(it)) }
        }
        return look(instrumentation.uiAutomation.rootInActiveWindow)
    }

    fun wide(what: BySelector): Int {
        var wide = 0
        trying { wide = reaches(what).visibleBounds.width() }
        return wide
    }

    /** A button or tab that says this and can be pressed. */
    fun button(words: String): BySelector = By.text(words).hasAncestor(By.clickable(true).enabled(true))

    /**
     * Once it stands still and nothing lies over it: the keyboard moves things as it comes and goes,
     * and what's under it can be found all the same, but a tap there is a tap on the keyboard. The
     * tabs float over the foot of a page the same way, and the clock over its top.
     */
    fun tap(what: BySelector, first: Direction = Direction.DOWN) = trying {
        val thing = still(what, first)
        if (!thing.isLongClickable || !pressed(thing)) thing.click()
    }

    /**
     * Where holding does something else it's pressed as TalkBack does it: when the phone is slow, a
     * finger that only taps can rest long enough to open the menu instead.
     */
    private fun pressed(thing: UiObject2): Boolean {
        val at = thing.visibleCenter
        val says = thing.contentDescription
        val here = Rect()
        val node = node { it.isLongClickable && it.contentDescription?.toString() == says && here.apply(it::getBoundsInScreen).contains(at.x, at.y) }
        return node?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true
    }

    fun tap(words: String) = tap(button(words))

    /** Taps a button that goes when it's pressed, again if it has to: a card that only just came up doesn't take the first tap. */
    fun close(words: String) {
        tap(words)
        until("\"$words\" doesn't go") { afresh().findObject(button(words))?.also { runCatching { it.click() } } == null }
    }

    /**
     * Holds it until its menu opens, a window of its own. The finger stays down that long: a phone that stands still for
     * a moment hears of a short hold only once it's over, and takes it for a tap.
     */
    fun hold(what: BySelector) = trying {
        val at = still(what).visibleCenter
        val before = windows()
        val finger = Finger(at)
        try {
            val end = SystemClock.uptimeMillis() + 10_000
            do SystemClock.sleep(600) while (windows() <= before && SystemClock.uptimeMillis() < end)
        } finally {
            finger.up()
        }
    }

    private fun windows(): Int = instrumentation.uiAutomation.run {
        clearCache()
        windows.count { it.type == AccessibilityWindowInfo.TYPE_APPLICATION }
    }

    /** A finger that is down on the screen from now on, until it's [up]. */
    private inner class Finger(private var at: Point) {
        private val down = SystemClock.uptimeMillis()

        init {
            touch(MotionEvent.ACTION_DOWN)
        }

        fun to(there: Point) {
            val from = at
            repeat(15) {
                at = Point(from.x + (there.x - from.x) * (it + 1) / 15, from.y + (there.y - from.y) * (it + 1) / 15)
                touch(MotionEvent.ACTION_MOVE)
                SystemClock.sleep(16)
            }
        }

        fun up() = touch(MotionEvent.ACTION_UP)

        private fun touch(action: Int) {
            val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, at.x.toFloat(), at.y.toFloat(), 0).apply { source = InputDevice.SOURCE_TOUCHSCREEN }
            check(instrumentation.uiAutomation.injectInputEvent(event, true)) { "the finger didn't reach the phone" }
            event.recycle()
        }
    }

    /**
     * Holds it until its menu opens, and carries it with the same finger. [to] looks where once it
     * moves: some of it is only there while something is carried.
     */
    fun carry(what: BySelector, to: () -> Point) = trying {
        val from = still(what).visibleCenter
        val finger = Finger(from)
        try {
            sees("Share")
            finger.to(Point(from.x, from.y - device.displayHeight / 20))
            doesNotSee(By.text("Share"))
            val there = to()
            Log.i("phone", "Carries $what to ${there.x},${there.y}")
            finger.to(there)
            SystemClock.sleep(300)
        } finally {
            finger.up()
        }
    }

    private fun still(what: BySelector, first: Direction = Direction.DOWN): UiObject2 {
        var found = reaches(what, first)
        var over: String? = null
        var looks = 0
        val end = SystemClock.uptimeMillis() + 15_000
        while (true) {
            val before = found.visibleBounds
            SystemClock.sleep(300)
            found = reaches(what)
            over = when {
                keyboard()?.contains(found.visibleCenter.x, found.visibleCenter.y) == true -> "the keyboard"
                underTabs(found) -> "the tabs"
                underClubTabs(found) -> "the club's tabs"
                found.visibleCenter.y < clock() -> "the clock"
                else -> null
            }
            if (over != null) Log.i("phone", "$what is under $over")
            if (found.visibleBounds == before && over == null) break
            // A little of the page the way it has to go. A tap on the clock's line never comes to the app.
            if (over != null && over != "the keyboard") nudge(if (over == "the tabs") Direction.UP else Direction.DOWN)
            // When the phone is slow and it has to be looked for again, the time alone is over after one look.
            if (++looks >= STILL && SystemClock.uptimeMillis() > end) throw AssertionError(if (over != null) "$what stayed under $over" else "$what never stood still")
        }
        Log.i("phone", "Taps $what at ${found.visibleBounds.toShortString()}")
        return found
    }

    /** How far down the clock's line comes, at the top of the screen. The page runs under it. */
    private fun clock(): Int = instrumentation.context.getSystemService(WindowManager::class.java).maximumWindowMetrics.windowInsets.getInsets(WindowInsets.Type.statusBars()).top

    /** Whether the tabs along the foot lie over it. Under a sheet they lie over nothing. */
    private fun underTabs(thing: UiObject2): Boolean {
        val tab = Rect()
        node { it.text?.toString() == "Social" }?.parent?.getBoundsInScreen(tab) ?: return false
        val under = tab.top > device.displayHeight * 3 / 4 && thing.visibleCenter.y >= tab.top
        // The tabs themselves, and Search beside them, stand in one row.
        return under && generateSequence(thing) { it.parent }.none { abs(it.visibleBounds.top - tab.top) <= 2 && abs(it.visibleBounds.bottom - tab.bottom) <= 2 }
    }

    /** Whether the tabs of a club's page lie over it: they stay near the top while the page runs under them. */
    private fun underClubTabs(thing: UiObject2): Boolean {
        val tabs = Rect()
        node { it.contentDescription?.toString() == "Club page" }?.getBoundsInScreen(tabs) ?: return false
        val at = thing.visibleCenter
        return tabs.contains(at.x, at.y) && generateSequence(thing) { it.parent }.none { it.visibleBounds == tabs || it.contentDescription == "Club page" }
    }

    /** Types into the box with this name. */
    fun fill(name: String, words: String) {
        val box = By.clazz("android.widget.EditText").enabled(true).hasDescendant(By.text(name))
        tap(box)
        // Everything moves once the keyboard is up. It isn't what's tested, so without one it goes on.
        val end = SystemClock.uptimeMillis() + 20_000
        while (keyboard() == null && SystemClock.uptimeMillis() < end) SystemClock.sleep(300)
        trying { reaches(box).text = words }
    }

    /** Back closes the keyboard when it stays up. When it isn't, or is on its way out, it would close the page. */
    fun closeKeyboard() {
        val end = SystemClock.uptimeMillis() + 3_000
        while (keyboard() != null) {
            if (SystemClock.uptimeMillis() > end) break
            SystemClock.sleep(300)
        }
        if (keyboard() == null) return
        Log.i("phone", "Presses Back to close the keyboard")
        device.pressBack()
        until("the keyboard stayed") { keyboard() == null }
    }

    /**
     * By itself, as when what was written is sent, and for long enough to press Back: the phone takes that for
     * the keyboard's until a moment after it's gone, or when it was about to come, and then the page stays.
     */
    fun keyboardGoes() {
        var since = SystemClock.uptimeMillis()
        until("the keyboard stayed") {
            val now = SystemClock.uptimeMillis()
            if (keyboard() != null) since = now
            now - since > GONE
        }
    }

    /**
     * The phone's own Back, to where it [to] says. A slow phone's keyboard can take one for itself seconds after
     * it's gone from the screen: then the page is as it was, and Back is pressed once more.
     */
    fun back(to: String) {
        device.pressBack()
        val end = SystemClock.uptimeMillis() + 8_000
        while (!afresh().hasObject(By.text(to))) {
            if (SystemClock.uptimeMillis() > end) {
                Log.i("phone", "Presses Back again")
                device.pressBack()
                break
            }
            SystemClock.sleep(300)
        }
        sees(to)
    }

    /** All of what can be pressed stands above the keyboard, which is up. */
    fun seesAboveKeyboard(words: String) = until("\"$words\" isn't above the keyboard") {
        val keys = keyboard()
        val thing = afresh().findObject(By.clickable(true).hasDescendant(By.text(words)))?.visibleBounds
        keys != null && thing != null && thing.bottom <= keys.top && thing.height() >= 44 * instrumentation.context.resources.displayMetrics.density
    }

    /** Where the keyboard is, when it's up. */
    private fun keyboard(): Rect? = instrumentation.uiAutomation.run {
        clearCache() // What it knows of the windows can be old.
        windows.find { it.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD }?.let { Rect().apply(it::getBoundsInScreen) }
    }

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
            notOurs()
            SystemClock.sleep(150)
        }
    }

    /** On a slow machine the phone's own System UI can hang while it starts, and what says so then lies over the app in every test. Ours hanging stays a failure. */
    private fun notOurs() = trying {
        val said = device.findObject(By.pkg("android").textEndsWith(" isn't responding"))?.text
        if (said != null && !said.startsWith("Book Worms")) device.findObject(By.res("android", "aerr_wait"))?.click()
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
        const val WEBSITE = 3000
        const val MAILPIT = 54324

        /** So many swipes come to both ends of a long page. */
        private const val BOTH_WAYS = 15

        /** No page is longer than this. */
        private const val MOST_SCREENS = 30

        /** A finger's pixels a second. */
        private const val SLOWLY = 2_000

        /** So many times it's looked at before it never stood still. */
        private const val STILL = 5

        /** Since when the keyboard is gone for good. */
        private const val GONE = 2_000
    }
}

fun isBluish(color: Int) = Color.blue(color) > Color.red(color) + 8

/**
 * A picture of the screen and what was on it, for a test that failed, before it is all [putBack].
 * Gradle brings them to the computer.
 */
class KeepsPictures(private val phone: Phone, private val putBack: () -> Unit) : TestWatcher() {
    override fun finished(description: Description) = putBack()

    override fun failed(e: Throwable, description: Description) {
        val folder = File(InstrumentationRegistry.getArguments().getString("additionalTestOutputDir") ?: return)
        runCatching {
            folder.mkdirs()
            phone.device.takeScreenshot(folder.resolve("${description.methodName}.png"))
            val page = folder.resolve("${description.methodName}.xml")
            phone.afresh().dumpWindowHierarchy(page)
            // In the log too, which can be read where the pictures can't be fetched.
            Log.i("phone", "On the screen: " + Regex("(?:text|content-desc)=\"([^\"]+)\"").findAll(page.readText()).joinToString(" | ") { it.groupValues[1] }.take(3_000))
        }.onFailure { Log.w("phone", "No picture", it) }
    }
}
