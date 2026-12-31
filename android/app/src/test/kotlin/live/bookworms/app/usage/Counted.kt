package live.bookworms.app.usage

import live.bookworms.rules.Screen
import live.bookworms.rules.Signal

/** Keeps what was counted, in the words that would be sent. */
class Counted(override var screen: Screen = Screen.Home) : Counts {
    val screens = mutableListOf<Screen>()
    val signals = mutableListOf<String>()

    override fun on(screen: Screen) {
        this.screen = screen
        screens += screen
    }

    override fun count(signal: Signal?) {
        if (signal != null) signals += (listOf(signal.type.word) + signal.details.values).joinToString(" · ")
    }
}
