package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * How a club looks. Who started it decorates its room, gives it a color, an emblem and a motto and has it hand out
 * superlatives. Somebody else in it sees all that, can't change it, and gets the club's card as a picture. A
 * stranger is handed no titles.
 */
@RunWith(AndroidJUnit4::class)
class ClubRoomPathTest : PhoneTest() {
    private val owner = reader("furnishing")
    private val member = reader("calling")
    private val stranger = reader("stranger")

    @Test fun aClubIsDressedByWhoRunsItAndSeenByWhoIsInIt() {
        val club = clubOfTwo(CLUB, BOOK, owner, member)

        signIn(owner)
        phone.tap(By.text("Reading $BOOK"))
        phone.tap("Shelf")
        phone.tap(By.desc("Decorate the club room"))
        phone.tap("Oak")
        // Everybody has every achievement here, so there's a cat to set out.
        phone.tap("Cat")
        save("Keepsakes")
        club(club, owner).run {
            assertEquals("oak", getString("room_shelf"))
            assertEquals("The first one made room", listOf("plant", "cat"), getJSONArray("room_keepsakes").let { List(it.length(), it::getString) })
        }

        phone.tap(By.desc("Club settings"), Direction.UP)
        phone.reaches(By.textStartsWith("Oak, 2 keepsakes"))
        phone.tap("Club look")
        // An emblem has inks by the same names, so the color comes first.
        phone.tap(By.desc("Forest"))
        phone.tap("Make an emblem")
        phone.fill("Motto", MOTTO)
        phone.closeKeyboard()
        save("Club motto")
        club(club, owner).run {
            assertEquals("#1f5136", getString("color"))
            assertEquals(MOTTO, getString("motto"))
            assertEquals("round", getJSONObject("emblem").getString("frame"))
            assertEquals("What somebody else's part of it is stays", "oak", getString("room_shelf"))
        }
        phone.tap(By.text("Hand out superlatives").hasAncestor(By.checkable(true)))
        phone.until("superlatives aren't on") { club(club, owner).getBoolean("superlatives") }
        phone.tap(By.desc("Back"))
        // The tab they left is still open.
        phone.reaches(By.desc("Decorate the club room"))
        phone.reaches(By.text(MOTTO), Direction.UP)
        leave(pages = 1)

        signIn(member)
        phone.tap(By.text("Reading $BOOK"))
        phone.reaches(By.text(MOTTO), Direction.UP)
        phone.tap("Shelf")
        phone.tap("Club card")
        phone.reaches(phone.button("Share"))
        assertFalse("They're offered to invite", phone.afresh().hasObject(By.text("Invite people")))
        phone.tap(By.desc("Close"))
        phone.doesNotSee(By.text("Tall (stories)"))
        assertFalse("They can decorate", phone.afresh().hasObject(By.desc("Decorate the club room")))
        phone.tap(phone.button("Members"), Direction.UP)
        phone.tap("2 members")
        phone.reaches(By.text("Titles start once the club has 3 members."))

        val before = club(club, owner).toString()
        for (change in listOf("""{"room_shelf":"white"}""", """{"room_keepsakes":[]}""", """{"color":null}""", """{"emblem":null}""", """{"motto":"Mine"}""", """{"superlatives":false}""")) {
            for (who in listOf(member, stranger)) runCatching { asks("PATCH", "rest/v1/clubs?id=eq.$club", JSONObject(change), who) }
            assertEquals("Somebody who doesn't run the club changed it with $change", before, club(club, owner).toString())
        }
        assertTrue("What a member is handed", titles(club, member)!!.getBoolean("enabled"))
        assertEquals("What a stranger is handed", null, titles(club, stranger))
        leave(pages = 2)
    }

    /** From the sheet, which [shows] this. */
    private fun save(shows: String) {
        phone.tap(By.clickable(true).enabled(true).hasDescendant(By.text("Save")).hasAncestor(By.hasDescendant(By.text(shows))))
        phone.doesNotSee(By.text(shows))
    }

    private fun club(id: String, seenBy: Reader) = all("clubs?select=room_shelf,room_keepsakes,color,emblem,motto,superlatives&id=eq.$id", seenBy).single()

    /** Null for who isn't in it. */
    private fun titles(club: String, seenBy: Reader): JSONObject? = JSONArray("[${asks("POST", "rest/v1/rpc/club_superlatives", JSONObject(mapOf("p_club" to club)), seenBy)}]").optJSONObject(0)

    private companion object {
        /** As reader.mjs named it. */
        const val BOOK = "The Lantern Keepers"
        const val CLUB = "Wren Street"
        const val MOTTO = "Slowly but surely"
    }
}
