package live.bookworms.rules

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Test

/** Sentences the iPhone app has and the website doesn't share: Android says them letter for letter. */
class IPhoneWordsTest {
    /** Every whole sentence in quotes in [file], after [from]. */
    private fun sentences(file: String, from: String): List<String> {
        val repository = File(checkNotNull(System.getProperty("shared.cases"))).parentFile.parentFile
        val text = File(repository, file).readText()
        check(from in text) { "$file has no $from" }
        val code = text.substringAfter(from).lines().filterNot { it.trim().startsWith("//") }.joinToString("\n")
        return Regex("\"([A-Z0-9][^\"\\\\\n]* [^\"\\\\\n]*\\.)\"").findAll(code).map { it.groupValues[1] }.toList()
    }

    @Test
    fun `explains a sign-in error in the iPhone app's words`() = assertEquals(
        sentences("ios/Aurora/Auth/SignInErrors.swift", "enum SignInErrors").toSet(),
        with(SignInWords) { setOf(OFFLINE, TOO_MANY, BAD_EMAIL, EMAIL_NOT_SENT, BAD_CODE, BAD_PASSWORD, SERVER_DOWN, CANCELED) },
    )

    @Test
    fun `says the same about a name and username`() = assertEquals(
        sentences("ios/Aurora/Auth/WelcomeView.swift", "enum WelcomeRules").toSet(),
        setOf(Usernames.HINT, Usernames.problem("", "ana"), Usernames.problem("a".repeat(61), "ana"), Usernames.problem("Ana", "a")),
    )

    @Test
    fun `explains a log it can't save in the iPhone app's words`() = assertEquals(
        sentences("ios/Aurora/Shelf/LogProgressSheet.swift", "private func compute()").toSet(),
        with(LogEntry.Words) { setOf(PAGE, PAGES, PAST_THE_END, TIME, LENGTH, TOO_LONG, PICK_CHAPTER, CHAPTER_TIME, MINUTES, PICK_FORMAT) },
    )

    @Test
    fun `offers the iPhone app's reasons to report`() {
        val repository = File(checkNotNull(System.getProperty("shared.cases"))).parentFile.parentFile
        val code = File(repository, "ios/Aurora/Services/SocialAPI.swift").readText().substringAfter("enum ReportReason").substringBefore("\n}")
        val theirs = Regex("case \\.(\\w+): \"([^\"]+)\"").findAll(code).associate { it.groupValues[1] to it.groupValues[2] }
        assertEquals(theirs, ReportReason.entries.associate { it.key to it.label })
    }
}
