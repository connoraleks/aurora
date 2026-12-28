package live.bookworms.rules

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class UsernamesTest {
    @Test
    fun `takes the usernames the website takes`() = replay<String, Boolean>("usernames") { Usernames.problem("Ana", it) == null }

    @Test
    fun `takes the names the website takes`() = replay<String, Boolean>("display-names") { Usernames.problem(it, "ana") == null }

    @Test
    fun `says what is wrong, the name first`() {
        assertEquals("Add a name.", Usernames.problem(" ", "ab"))
        assertEquals("Keep your name under 60 characters.", Usernames.problem("a".repeat(61), "ab"))
        assertEquals("Use 3 to 24 lowercase letters, numbers or underscores for your username.", Usernames.problem("Ana", "ab"))
        assertNull(Usernames.problem("Ana", "ana"))
    }

    @Test
    fun `saves a username the way the database keeps it`() = assertEquals("ana_1", Usernames.clean(" Ana_1 "))

    @Test
    fun `knows a name that is only the start of the email`() {
        assertTrue(Usernames.looksLikeEmailName("Ana.reads", "ana.reads@example.com"))
        assertFalse(Usernames.looksLikeEmailName("Ana", "ana.reads@example.com"))
        assertFalse(Usernames.looksLikeEmailName("Ana", null))
        assertFalse(Usernames.looksLikeEmailName("", ""))
    }
}
