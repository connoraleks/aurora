package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import java.time.LocalDate
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith

/**
 * What a club read before it came here. Who runs it finds a book, says when that was, makes it the favorite and
 * takes it off again. A member sees all of it and changes nothing, nobody hears of it, and a stranger is turned
 * down. In December and January Home asks who runs it for a goal first, which they close.
 */
@RunWith(AndroidJUnit4::class)
class PastBooksPathTest : PhoneTest() {
    private val owner = reader("remembering")
    private val member = reader("listening")
    private val stranger = reader("stranger")

    @Test fun aClubRemembersWhatItRead() {
        val club = clubOfTwo(CLUB, BOOK, owner, member)
        val heard = heard(member)

        signIn(owner)
        phone.reaches(By.text("Arrange Home"))
        saysNoToTheNewYearsGoal()

        phone.tap(By.text("Reading $BOOK"), Direction.UP)
        phone.tap("Shelf")
        phone.tap("Add past books")
        phone.sees(By.textEndsWith("They go on the club's shelf, and nobody gets an alert."))
        // In the website's catalog (e2e/outside-world.mjs), and in nobody's library.
        phone.fill("Search for a book the club read", "salt road")
        phone.closeKeyboard()
        phone.tap(By.desc("Pick $READ"))
        phone.reaches(By.text("On their way to the shelf"))
        phone.tap(By.desc("Year, $READ: Not sure"))
        phone.tap("2024")
        phone.tap(By.desc("Month, $READ: Just the year"))
        phone.tap("March")
        phone.tap("Add 1 book")
        phone.doesNotSee(By.text("On their way to the shelf"))
        assertEquals("What the club has read", listOf(listOf(READ, 2024, 3, false)), shelf(club, member))

        phone.tap(phone.button("Reading"), Direction.UP)
        phone.tap("Books")
        phone.tap(By.desc("Change $READ"))
        phone.sees("When the club read it")
        phone.tap(By.text("Club favorite").hasAncestor(By.checkable(true)))
        phone.tap("Save")
        phone.doesNotSee(By.text("When the club read it"))
        phone.reaches(By.text("Club favorite · Mar 2024"))
        assertEquals("What the club has read", listOf(listOf(READ, 2024, 3, true)), shelf(club, member))
        leave()

        signIn(member)
        phone.tap(By.text("Reading $BOOK"))
        phone.tap("Books")
        phone.reaches(By.text("Club favorite · Mar 2024"))
        assertFalse("They can add to it", phone.afresh().hasObject(By.text("Add past books")))
        assertFalse("They can change it", phone.afresh().hasObject(By.desc("Change $READ")))
        val one = all("club_books?select=id,book_id&status=eq.finished&club_id=eq.$club", member).single()
        for ((who, by) in listOf("A member" to member, "A stranger" to stranger)) {
            assertRefused("$who added to it") {
                asks("POST", "rest/v1/rpc/add_past_club_books", JSONObject(mapOf("p_club" to club, "p_books" to JSONArray(listOf(JSONObject(mapOf("book_id" to copy(member, BOOK).getString("book_id"))))))), by)
            }
            assertRefused("$who picked the favorite") { asks("POST", "rest/v1/rpc/set_club_favorite", JSONObject(mapOf("p_club_book" to one.getString("id"), "p_on" to false)), by) }
            // Of what isn't theirs to change no row is found, which is no refusal.
            runCatching { asks("DELETE", "rest/v1/club_books?id=eq.${one.getString("id")}", reader = by) }
        }
        assertEquals("What's left once they tried", listOf(listOf(READ, 2024, 3, true)), shelf(club, owner))
        assertEquals("What a stranger is handed", emptyList<List<Any>>(), shelf(club, stranger))
        assertEquals("They heard of it", heard, heard(member))
        leave()

        signIn(owner)
        phone.tap(By.text("Reading $BOOK"))
        phone.tap("Books")
        phone.tap(By.desc("Change $READ"))
        phone.tap("Take off the shelf")
        phone.sees("Take $READ off the club's shelf?")
        phone.tap(By.clickable(true).hasDescendant(By.text("Take off the shelf")).hasAncestor(By.hasDescendant(By.text("Its discussion goes with it, for everyone."))))
        phone.reaches(By.textStartsWith("Nothing yet. Add what the club read"))
        assertEquals("What's left on it", emptyList<List<Any>>(), shelf(club, member))
        leave()
    }

    /** The card for it is there for two months. Closed it stays away on every device. */
    private fun saysNoToTheNewYearsGoal() {
        val today = LocalDate.now()
        val year = when (today.monthValue) {
            12 -> today.year + 1
            1 -> today.year
            else -> return phone.doesNotSee(By.textEndsWith(" reading goal"))
        }
        phone.reaches(By.text("Set your $year reading goal"), Direction.UP)
        phone.tap(By.desc("Hide reading goal card"))
        phone.doesNotSee(By.text("Set your $year reading goal"))
        phone.until("the account doesn't know it was closed") { all("signup_answers?select=goal_prompt_closed_for&user_id=eq.${owner.id}", owner).single().optInt("goal_prompt_closed_for") == year }
    }

    /** What the club has read as [seenBy] is handed it: each with its year, its month, and whether it's the favorite. */
    private fun shelf(club: String, seenBy: Reader): List<List<Any>> = all("club_books?select=read_year,read_month,is_favorite,book:books(title)&status=eq.finished&club_id=eq.$club", seenBy)
        .map { listOf(it.getJSONObject("book").getString("title"), it.getInt("read_year"), it.getInt("read_month"), it.getBoolean("is_favorite")) }

    /** How much there is in their bell. */
    private fun heard(by: Reader) = all("notifications?select=id", by).size

    private companion object {
        /** As reader.mjs named them. */
        const val BOOK = "The Bell at Farrow"
        const val CLUB = "Long Evenings"
        const val READ = "The Salt Road"
    }
}
