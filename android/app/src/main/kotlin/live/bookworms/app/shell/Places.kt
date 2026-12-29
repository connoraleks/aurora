package live.bookworms.app.shell

import android.os.Bundle
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateList
import androidx.navigation3.runtime.NavKey

enum class Tab { Home, Library, Social, You, Search }

/** Where a tab starts. Pages opened on it go on top. */
data class FirstPage(val tab: Tab) : NavKey

/**
 * Where you are in the app: the open tab, and the pages opened on each. The tab comes back after
 * the phone closed the app, for the account that was on it and nobody else.
 *
 * The pages opened on a tab aren't kept yet: there are none so far. Whoever adds the first keeps
 * them here too, as LastPlace does on the iPhone.
 */
class Places {
    var tab by mutableStateOf(Tab.Home)
        private set

    /** Goes up with each tap on the open tab when it's on its first page already, which then goes to its top. */
    var toTop by mutableIntStateOf(0)
        private set

    private val stacks = Tab.entries.associateWith { mutableStateListOf<NavKey>(FirstPage(it)) }
    private var owner: String? = null

    fun stack(tab: Tab): SnapshotStateList<NavKey> = stacks.getValue(tab)

    /** A tap on a tab. On the open one it goes back to its first page, and from there to that one's top. */
    fun select(tab: Tab) {
        when {
            tab != this.tab -> this.tab = tab
            stack(tab).size > 1 -> toFirstPage(tab)
            else -> toTop++
        }
    }

    /** Closes the top page, else goes to Home. False when there's nothing left but to leave the app. */
    fun back(): Boolean {
        val pages = stack(tab)
        when {
            pages.size > 1 -> pages.removeAt(pages.lastIndex)
            tab != Tab.Home -> tab = Tab.Home
            else -> return false
        }
        return true
    }

    /** [owner] is signed in: what was kept stays if it was theirs. */
    fun restore(owner: String) {
        if (owner != this.owner) forget()
        this.owner = owner
    }

    fun forget() {
        owner = null
        tab = Tab.Home
        Tab.entries.forEach(::toFirstPage)
    }

    private fun toFirstPage(tab: Tab) = stack(tab).run { removeRange(1, size) }

    fun save() = Bundle().apply {
        putString(OWNER, owner)
        putString(TAB, tab.name)
    }

    companion object {
        private const val OWNER = "owner"
        private const val TAB = "tab"

        fun of(saved: Bundle?) = Places().apply {
            owner = saved?.getString(OWNER)
            tab = Tab.entries.find { it.name == saved?.getString(TAB) } ?: Tab.Home
        }
    }
}
