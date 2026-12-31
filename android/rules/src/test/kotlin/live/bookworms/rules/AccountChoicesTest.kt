package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AccountChoicesTest {
    @Serializable
    data class Choice(val key: String?, val label: String)

    @Serializable
    data class Question(val choices: List<Choice>, val usual: String?)

    private fun question(choices: List<AccountChoice>, usual: AccountChoice) = Question(choices.filter { it.key != null }.map { Choice(it.key, it.label) }, usual.key)

    @Test fun `each question has the website's answers, and its answer for who never chose or chose something newer`() = replay<String, Question>("account-choices") { column ->
        when (column) {
            "icon_size" -> question(IconSize.entries, IconSize.of("huge"))
            "default_format" -> question(UsualFormat.entries, UsualFormat.of("scroll"))
            "progress_unit" -> question(ProgressUnit.entries, ProgressUnit.of("chapters"))
            "shelf_visibility" -> question(WhoSees.entries, WhoSees.of("neighbors"))
            "friend_requests_from" -> question(RequestsFrom.entries, RequestsFrom.of("neighbors"))
            else -> question(MessagesFrom.entries, MessagesFrom.of("everyone"))
        }
    }

    @Test fun `a kept answer is found again`() {
        assertEquals(WhoSees.OnlyMe, WhoSees.of("only_me"))
        assertEquals(UsualFormat.Mix, UsualFormat.of(null))
        assertEquals("A mix", UsualFormat.Mix.label)
        assertEquals(UsualFormat.Audiobook, UsualFormat.of("audiobook"))
    }

    @Test fun `the lines both apps say`() = replay<String, String>("account-hints") { if (it == "messages_from") MessagesFrom.HINT else WEEKLY_PICKS_HINT }

    @Test fun `favorite genres are kept as the website keeps them`() = replay<List<String>, List<String>>("favorite-genres", FavoriteGenres::of)

    @Serializable
    data class Suggested(val genres: List<String>, val most: Int)

    @Test fun `a genre is picked and taken off by one tap, and your own words join them while there's room`() {
        val two = listOf("Horror", "Cozy crime")
        assertEquals(listOf("Horror", "Cozy crime", "Poetry"), FavoriteGenres.picking(two, "poetry"))
        assertEquals(listOf("Horror"), FavoriteGenres.picking(two, "COZY crime"))
        assertEquals(two + "Westerns", FavoriteGenres.adding(two, " westerns "))
        assertEquals(two, FavoriteGenres.adding(two, "horror"))
        assertNull(FavoriteGenres.adding(two, "  "))
        val full = List(FavoriteGenres.MOST) { "Genre $it" }
        assertNull(FavoriteGenres.adding(full, "One more"))
        assertEquals(full, FavoriteGenres.adding(full, "genre 3"))
        assertEquals(full, FavoriteGenres.picking(full, "One more"))
    }

    @Test fun `the genres it suggests`() = replay<String, Suggested>("suggested-genres") { Suggested(FavoriteGenres.SUGGESTED, FavoriteGenres.MOST) }

    @Test fun `who can see your library, in the words under one of your shelves`() = replay<String?, String>("library-audience") { WhoSees.of(it).audience }

    @Serializable
    data class Shelf(val label: String, val hint: String)

    @Test fun `who can see one of your own shelves`() = replay<String, Shelf>("shelf-audience") { key -> ShelfAudience.of(key).run { Shelf(label, hint) } }

    @Test fun `a shelf nobody chose for is seen by whoever sees your library`() {
        assertEquals(ShelfAudience.Library, ShelfAudience.of(null))
        assertEquals("Same as my library (friends and clubmates)", ShelfAudience.Library.said(WhoSees.FriendsAndClubs))
        assertEquals("Only me", ShelfAudience.Private.said(WhoSees.Everyone))
    }
}
