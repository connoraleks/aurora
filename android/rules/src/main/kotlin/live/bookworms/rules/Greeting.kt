package live.bookworms.rules

import java.time.LocalDateTime
import java.time.format.TextStyle
import java.util.Locale

/** The two lines at the top of Home: "Monday morning" and "Good morning" (Greeting in ShelfModel.swift). */
data class Greeting(val overline: String, val greeting: String) {
    companion object {
        fun at(now: LocalDateTime): Greeting {
            val weekday = now.dayOfWeek.getDisplayName(TextStyle.FULL, Locale.US)
            return when (now.hour) {
                in 0..4 -> Greeting("$weekday night", "Up late")
                in 5..11 -> Greeting("$weekday morning", "Good morning")
                in 12..17 -> Greeting("$weekday afternoon", "Good afternoon")
                else -> Greeting("$weekday evening", "Good evening")
            }
        }
    }
}
