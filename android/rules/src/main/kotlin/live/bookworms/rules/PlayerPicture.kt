package live.bookworms.rules

/** Gets a picture of a player ready to be read (clearPicture in src/domain/player-screenshot.ts). */
object PlayerPicture {
    /** Makes it gray, dark on light and stretched for contrast, in place. One color a dot, as Android keeps them. */
    fun clear(pixels: IntArray) {
        var sum = 0.0
        for (i in pixels.indices) {
            val color = pixels[i]
            val gray = 0.299 * (color shr 16 and 0xFF) + 0.587 * (color shr 8 and 0xFF) + 0.114 * (color and 0xFF)
            pixels[i] = whole(gray)
            sum += gray
        }
        val invert = sum / pixels.size < 128
        for (i in pixels.indices) {
            val gray = if (invert) 255 - pixels[i] else pixels[i]
            pixels[i] = OPAQUE or whole((gray - 128) * 1.6 + 128) * 0x010101
        }
    }

    /** As a browser's canvas keeps it: a half goes to the even side. */
    private fun whole(gray: Double): Int = Math.rint(gray.coerceIn(0.0, 255.0)).toInt()

    private const val OPAQUE = 0xFF shl 24
}
