package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Test

class OwnShelvesTest {
    private val libraries = known<List<KnownCopy>>("library-books").mapValues { (_, copies) -> copies.map { it.book() } }

    @Serializable
    data class Order(val key: String, val label: String, val note: String?, val button: String)

    @Test fun `the orders, and yours for one this version doesn't know`() = replay<String?, Order>("own-shelf-orders") { kept ->
        ShelfOrder.of(kept).run { Order(key, label, note, OwnShelves.USE_MINE) }
    }

    @Serializable
    data class Sort(val library: String, val sort: String)

    @Test fun `each order stands as on the website`() = replay<Sort, List<String>>("own-shelf-sorts") { q ->
        OwnShelves.sorted(libraries.getValue(q.library), ShelfOrder.of(q.sort)).map { it.id }
    }

    @Serializable
    data class Naming(val typed: String, val taken: List<String>)

    @Serializable
    data class Named(val name: String?, val wrong: String?)

    @Test fun `a name as it's kept, or why it can't be`() = replay<Naming, Named>("own-shelf-names") { q ->
        when (val name = OwnShelves.name(q.typed, q.taken)) {
            is ShelfName.Fine -> Named(name.name, null)
            is ShelfName.Wrong -> Named(null, name.words)
        }
    }

    @Serializable
    data class Mine(val id: String, val title: String, val authors: List<String>)

    @Serializable
    data class Picking(val typed: String, val opened: Set<String>, val fromCatalog: Set<String>)

    @Test fun `offers the books of yours that the website offers`() {
        val books = known<List<Mine>>("own-shelf-library").values.single()
        replay<Picking, List<String>>("own-shelf-picks") { q ->
            OwnShelves.picks(q.typed, books, q.opened, q.fromCatalog, { it.id }) { SearchMatch.Item(it.title, it.authors) }.map { it.id }
        }
    }
}
