package live.bookworms.app.design

import android.app.Activity
import android.view.View
import android.view.ViewGroup
import android.view.accessibility.AccessibilityNodeInfo
import org.robolectric.util.ReflectionHelpers

/** One thing as the phone hands it to TalkBack. Compose's own tests see more: they also find what has no size. */
class Heard(val kind: String, val text: String?, val description: String?, val clickable: Boolean, val enabled: Boolean, val inside: List<Heard>) {
    /** This and everything in it. */
    val all: List<Heard> get() = listOf(this) + inside.flatMap { it.all }
}

/** What the phone hands to TalkBack for the screen that is showing. */
fun Activity.heard(): Heard {
    val page = checkNotNull(window.decorView.composed()) { "No Compose on this screen" }
    fun of(id: Int): Heard? {
        val node = page.accessibilityNodeProvider.createAccessibilityNodeInfo(id) ?: return null
        val inside = (0 until node.childCount).mapNotNull { i ->
            // The number of a node is the upper half of what its parent knows it by.
            val child: Long = ReflectionHelpers.callInstanceMethod(AccessibilityNodeInfo::class.java, node, "getChildId", ReflectionHelpers.ClassParameter.from(Int::class.java, i))
            of((child shr 32).toInt())
        }
        return Heard(node.className.toString(), node.text?.toString(), node.contentDescription?.toString(), node.isClickable, node.isEnabled, inside)
    }
    return checkNotNull(of(View.NO_ID))
}

private fun View.composed(): View? =
    if (javaClass.simpleName == "AndroidComposeView") this
    else (this as? ViewGroup)?.let { group -> (0 until group.childCount).firstNotNullOfOrNull { group.getChildAt(it).composed() } }
