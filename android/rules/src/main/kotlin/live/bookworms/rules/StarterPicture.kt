package live.bookworms.rules

import java.util.Locale

/** A ready-made drawing in a color. */
data class ReadyPicture(val picture: String, val color: String)

/**
 * The picture a new reader starts with. It follows from their id, so it is the same on every
 * device (starterPicture in src/domain/profile-picture.ts).
 */
object StarterPicture {
    private val pictures = listOf("worm", "cat", "owl", "fox", "dragon", "ghost", "tea", "lamp", "moon", "phones", "mushroom", "stack")
    private val colors = listOf("brick", "amber", "moss", "teal", "blue", "plum", "rose", "ink")

    fun of(userId: String): ReadyPicture {
        var hash = 0x811c9dc5u
        for (letter in userId.lowercase(Locale.ROOT)) hash = (hash xor letter.code.toUInt()) * 0x01000193u
        val at = hash.toLong()
        return ReadyPicture(pictures[(at % pictures.size).toInt()], colors[(at / pictures.size % colors.size).toInt()])
    }
}
