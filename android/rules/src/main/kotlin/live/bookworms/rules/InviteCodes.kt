package live.bookworms.rules

/** The ten characters that let somebody into a club (src/domain/invites.ts). */
object InviteCodes {
    private const val LENGTH = 10
    private val whole = Regex("[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{$LENGTH}")

    /** Without the spaces and dashes somebody typed. */
    fun normalize(typed: String): String = typed.uppercase().filter { it in 'A'..'Z' || it in '0'..'9' }

    fun isWhole(typed: String): Boolean = whole.matches(normalize(typed))

    /** XXXXX-XXXXX, easier to read aloud. */
    fun format(code: String): String = normalize(code).let { if (it.length == LENGTH) "${it.take(LENGTH / 2)}-${it.drop(LENGTH / 2)}" else it }

    /** The code in a pasted invite link, or the one that was typed. */
    fun extract(typed: String): String = normalize(LINK.find(typed)?.groupValues?.get(1) ?: typed)

    private val LINK = Regex("/join/([^/?#\\s]+)")
}
