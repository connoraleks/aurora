package live.bookworms.rules

/** Covers swear words and slurs in what others wrote, unless you turned that off (src/domain/moderation.ts). */
object WordFilter {
    private val WORDS = """
        fuck fucks fucked fucker fuckers fucking fuckin motherfucker motherfuckers motherfucking shit shits
        shitty bullshit bitch bitches cunt cunts asshole assholes arsehole arseholes bastard bastards dick
        dicks dickhead dickheads cocksucker cocksuckers twat twats wanker wankers pussy slut sluts slutty whore
        whores blowjob blowjobs handjob handjobs dumbass dumbasses nigger niggers nigga niggas faggot faggots
        fag fags dyke dykes tranny trannies retard retards retarded kike kikes spic spics gook gooks wetback
        wetbacks paki pakis raghead ragheads towelhead towelheads kys
    """.split(Regex("\\s+")).filter { it.isNotEmpty() }

    /** Names too. With a capital they stay: "Moby-Dick", "Dick Van Dyke". */
    private val ALSO_NAMES = setOf("dick", "bastard", "dyke")

    // Letters, digits and _ as the website counts them, whatever the phone does.
    private const val LETTER = "[A-Za-z0-9_]"
    private val pattern = Regex("(?<!$LETTER)(${WORDS.joinToString("|")})(?!$LETTER)", RegexOption.IGNORE_CASE)

    fun shown(text: String, on: Boolean = true): String = if (!on) text else pattern.replace(text) { match ->
        val word = match.value
        if (word.lowercase() in ALSO_NAMES && word[0].isUpperCase()) word else word.take(1) + "•".repeat(word.length - 1)
    }
}
