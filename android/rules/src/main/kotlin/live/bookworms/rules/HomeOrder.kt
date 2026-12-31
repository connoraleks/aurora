package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/**
 * Home's cards, in the order they usually have. A [wide] one runs the full width of Home, and the
 * others stand two to a row where there's room.
 */
@Serializable
enum class HomeCard(val key: String, val label: String, val hint: String, val wide: Boolean = false) {
    @SerialName("current") Current("current", "Continue reading", "The book you're in, ready to pick up"),
    @SerialName("league") League("league", "Last week's league", "How your friends' league ended, on Mondays", wide = true),
    @SerialName("friends") Friends("friends", "Reading now", "Friends who are reading right now", wide = true),
    @SerialName("week") Week("week", "This week", "Your streak, the week's reading and your goal"),
    @SerialName("also") Also("also", "Also reading", "The other books you have on the go"),
    @SerialName("clubs") Clubs("clubs", "Your clubs", "Your clubs and what they're reading"),
    @SerialName("next") Next("next", "Up next", "The next books on your list", wide = true),
}

/** Home as you arranged it: every card in your order, and those switched off (src/domain/home-arrangement.ts). */
data class HomeOrder(val order: List<HomeCard> = HomeCard.entries, val hidden: Set<HomeCard> = emptySet()) {
    /** The cards Home shows, top to bottom. */
    val shown: List<HomeCard> get() = order.filter { it !in hidden }

    /** Whether they're in the usual order. Some can be hidden. */
    val usual: Boolean get() = order == HomeCard.entries

    /** The order and the hidden ones as they're kept: nothing for the usual order. */
    val stored: Pair<List<String>, List<String>> get() = (if (usual) emptyList() else order.map { it.key }) to order.filter { it in hidden }.map { it.key }

    /** The same with these [cards] in a new order, in the places they had. The others stay where they are: the iPhone and the website have more cards. */
    fun placing(cards: List<HomeCard>): HomeOrder {
        val next = cards.iterator()
        return copy(order = order.map { if (it in cards) next.next() else it })
    }

    fun showing(card: HomeCard, on: Boolean): HomeOrder = copy(hidden = if (on) hidden - card else hidden + card)

    /** Home with the book first: the [strips] right under it, the card at its [side], and the [rest]. */
    data class Lead(val strips: List<HomeCard>, val side: HomeCard?, val rest: List<HomeCard>)

    companion object {
        /**
         * From what's kept. A card that was never placed comes right after the one it usually
         * follows. The first of all follows nothing and goes last, so your own first card stays first.
         */
        fun of(order: List<String>, hidden: List<String>): HomeOrder {
            val placed = known(order).toMutableList()
            HomeCard.entries.forEachIndexed { at, card ->
                if (card in placed) return@forEachIndexed
                if (at == 0) placed += card else placed.add(placed.indexOf(HomeCard.entries[at - 1]) + 1, card)
            }
            return HomeOrder(placed, known(hidden).toSet())
        }

        private fun known(keys: List<String>): List<HomeCard> = keys.distinct().mapNotNull { key -> HomeCard.entries.find { it.key == key } }

        /** The short ones, which stand under the book or at the top. */
        private val STRIPS = setOf(HomeCard.League, HomeCard.Friends)

        /** How many of the [cards] at the top are short. */
        fun strips(cards: List<HomeCard>): Int = cards.takeWhile { it in STRIPS }.size

        /**
         * With the book first, the news and the short cards after it go under it, and the next one
         * [beside][Lead.side] all that where two fit. Null when another card is first: the news go on top then.
         */
        fun lead(cards: List<HomeCard>): Lead? {
            if (cards.firstOrNull() != HomeCard.Current) return null
            val after = cards.drop(1)
            val strips = strips(after)
            val side = after.getOrNull(strips)?.takeIf { !it.wide }
            return Lead(after.take(strips), side, after.drop(strips + if (side == null) 0 else 1))
        }

        /** Two to a row. A wide one has its own, and so has one left without another. */
        fun rows(cards: List<HomeCard>): List<List<HomeCard>> = buildList {
            var waiting: HomeCard? = null
            for (card in cards) {
                val before = waiting
                waiting = null
                when {
                    card.wide -> { before?.let { add(listOf(it)) }; add(listOf(card)) }
                    before != null -> add(listOf(before, card))
                    else -> waiting = card
                }
            }
            waiting?.let { add(listOf(it)) }
        }
    }
}
