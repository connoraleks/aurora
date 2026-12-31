package live.bookworms.rules

/**
 * Which kind of picture somebody has. Each is a file of their own, so every app shows it as it would
 * a photo, and its name says which it is (src/domain/profile-picture.ts).
 */
sealed interface ProfilePicture {
    data object None : ProfilePicture

    /** A drawing only a newer app knows is one too. */
    data object Photo : ProfilePicture

    /** Their bookplate. */
    data object Plate : ProfilePicture
    data class Ready(val picture: ReadyPicture) : ProfilePicture

    companion object {
        private val PLATE = Regex("bookplate-[0-9]+\\.png")
        private val READY = Regex("ready-([a-z]+)-([a-z]+)-[0-9]+\\.png")

        fun of(url: String?): ProfilePicture {
            if (url.isNullOrEmpty()) return None
            val file = url.split('?', '#').first().substringAfterLast('/')
            if (PLATE.matches(file)) return Plate
            val (picture, color) = READY.matchEntire(file)?.destructured ?: return Photo
            return if (picture in StarterPicture.pictures && color in StarterPicture.colors) Ready(ReadyPicture(picture, color)) else Photo
        }

        /** Whether a page draws their bookplate itself, large, where their picture would stand: never beside a copy of itself. */
        fun plateStandsFor(url: String?): Boolean = of(url).let { it == None || it == Plate }

        // A new name each time, so no old copy is shown.
        fun fileName(picture: ReadyPicture, now: Long) = "ready-${picture.picture}-${picture.color}-$now.png"
        fun plateFileName(now: Long) = "bookplate-$now.png"
        fun photoFileName(now: Long) = "$now.jpg"

        private val SHOWN_IN = mapOf(
            "worm" to "plum", "cat" to "teal", "owl" to "rose", "fox" to "ink", "dragon" to "amber", "ghost" to "blue",
            "tea" to "brick", "lamp" to "moss", "moon" to "ink", "phones" to "rose", "mushroom" to "teal", "stack" to "plum",
        )

        /** A drawing in the color it has where all of them stand together. */
        fun shownIn(picture: String) = ReadyPicture(picture, SHOWN_IN.getValue(picture))
    }
}
