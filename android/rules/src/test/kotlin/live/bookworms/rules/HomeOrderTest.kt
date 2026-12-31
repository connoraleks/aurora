package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

class HomeOrderTest {
    @Serializable
    private data class Stored(val order: List<String>, val hidden: List<String>)

    @Serializable
    private data class Home(val order: List<HomeCard>, val shown: List<HomeCard>, val usual: Boolean, val stored: Stored)

    private val here = setOf(HomeCard.Current, HomeCard.Week, HomeCard.Also, HomeCard.Next)

    @Test
    fun `your order, with cards you never placed where they usually are`() = replay<Stored, Home>("home-order") {
        val home = HomeOrder.of(it.order, it.hidden)
        Home(home.order, home.shown, home.usual, home.stored.let { (order, hidden) -> Stored(order, hidden) })
    }

    @Test
    fun `two to a row, and the wide ones on their own`() = replay<List<HomeCard>, List<List<HomeCard>>>("home-rows") { HomeOrder.rows(it) }

    @Serializable
    private data class Around(val strips: List<HomeCard>, val side: HomeCard?, val rest: List<HomeCard>)

    @Serializable
    private data class Led(val lead: Around?, val strips: Int)

    @Test
    fun `with the book first, what goes under it and what stands beside it`() = replay<List<HomeCard>, Led>("home-lead") {
        Led(HomeOrder.lead(it)?.let { (strips, side, rest) -> Around(strips, side, rest) }, HomeOrder.strips(it))
    }

    @Test
    fun `moving the cards an app has leaves the others in their places`() {
        val home = HomeOrder.of(listOf("clubs", "current", "league", "week", "friends", "also", "next"), listOf("league"))
        val moved = home.placing(listOf(HomeCard.Next, HomeCard.Current, HomeCard.Also, HomeCard.Week))
        assertEquals(listOf("clubs", "next", "league", "current", "friends", "also", "week"), moved.stored.first)
        assertEquals(listOf("league"), moved.stored.second)
        assertEquals(home, home.placing(home.order.filter { it in here }))
    }

    @Test
    fun `a card can be switched off and on`() {
        val home = HomeOrder.of(emptyList(), listOf("clubs"))
        val off = home.showing(HomeCard.Week, false)
        assertEquals(setOf(HomeCard.Clubs, HomeCard.Week), off.hidden)
        assertEquals(home, off.showing(HomeCard.Week, true))
        assertEquals(off, off.showing(HomeCard.Week, false))
    }

    @Test
    fun `each card says what it is, as on the iPhone`() {
        assertEquals("Continue reading" to "The book you're in, ready to pick up", HomeCard.Current.run { label to hint })
        assertEquals("This week" to "Your streak, the week's reading and your goal", HomeCard.Week.run { label to hint })
        assertEquals("Also reading" to "The other books you have on the go", HomeCard.Also.run { label to hint })
        assertEquals("Up next" to "The next books on your list", HomeCard.Next.run { label to hint })
    }
}
