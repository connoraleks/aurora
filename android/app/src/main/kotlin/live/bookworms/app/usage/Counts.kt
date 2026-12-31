package live.bookworms.app.usage

import androidx.compose.runtime.staticCompositionLocalOf
import live.bookworms.rules.Screen
import live.bookworms.rules.Signal

/** What screens and their models tell the usage stats. Whether it's sent is not theirs to know. */
interface Counts {
    /** The page that's on. */
    val screen: Screen

    fun on(screen: Screen)

    /** Null counts nothing: it has a value that's on no list. */
    fun count(signal: Signal?)
}

object NoCounts : Counts {
    override val screen = Screen.Other
    override fun on(screen: Screen) = Unit
    override fun count(signal: Signal?) = Unit
}

val LocalCounts = staticCompositionLocalOf<Counts> { NoCounts }
