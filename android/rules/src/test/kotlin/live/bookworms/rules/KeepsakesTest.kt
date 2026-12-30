package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Test

class KeepsakesTest {
    private fun of(key: String) = Keepsake.entries.single { it.key == key }
    private fun List<Keepsake>.keys() = map { it.key }

    @Serializable
    data class Spot(val section: String, val before: String? = null, val order: Double? = null)
    private fun Spot.read() = KeepsakeSpot(section, before, order)
    private fun KeepsakeSpot.told() = Spot(section, before, order)
    private fun Map<String, Spot>.read() = entries.associate { (key, spot) -> of(key) to spot.read() }
    private fun Map<Keepsake, KeepsakeSpot>.told() = entries.associate { (keepsake, spot) -> keepsake.key to spot.told() }

    @Serializable
    data class One(val name: String, val stamp: String, val stampName: String, val goal: String, val tall: Double, val label: List<String?>)

    @Test fun `every keepsake, and what it comes with`() {
        replay<String, One>("keepsakes") { key ->
            val it = of(key)
            One(it.label, it.stamp, it.stampName, it.goal, it.tall, ShelfLabel.keepsake(it).run { listOf(number, title, (second as? SecondLine.Text)?.text, end) })
        }
        assertEquals("in the website's order", cases("keepsakes").map { (key) -> key.toString().trim('"') }, Keepsake.entries.keys())
        assertEquals("Plant, a keepsake from the On a roll stamp", Keepsake.Plant.says)
    }

    @Serializable
    data class Layer(val d: String, val fill: String?, val stroke: String?, val width: Double?, val opacity: Double?)

    @Test fun `it's drawn as on the website`() = replay<String, List<Layer>>("keepsake-art") { key -> of(key).art.map { Layer(it.path, it.fill, it.stroke, it.width, it.opacity) } }

    @Test fun `only known ones are out, none twice, seven at most`() = replay<JsonElement, List<String>>("keepsakes-clean") { Keepsakes.clean(it).keys() }

    @Test fun `where they were moved to, as far as it can be read`() = replay<JsonElement, Map<String, Spot>>("keepsake-spots-clean") { Keepsakes.cleanSpots(it).told() }

    @Test fun `spots are written as they are read`() {
        val spots = mapOf(Keepsake.Plant to KeepsakeSpot("want", "a", 1.5), Keepsake.Cat to KeepsakeSpot("reading"))
        assertEquals("""{"plant":{"section":"want","before":"a","order":1.5},"cat":{"section":"reading"}}""", Keepsakes.json(spots).toString())
        assertEquals(spots, Keepsakes.cleanSpots(Keepsakes.json(spots)))
    }

    @Test fun `each comes with a stamp`() = replay<List<String>, List<String>>("keepsakes-earned") { Keepsakes.earned(it).keys() }

    @Serializable
    data class Toggle(val out: List<String>, val keepsake: String, val earned: List<String>)

    @Serializable
    data class Toggled(val out: List<String>?, val error: String?)

    @Test fun `setting one out, and putting it away`() = replay<Toggle, Toggled>("keepsake-toggles") { (out, keepsake, earned) ->
        when (val now = Keepsakes.toggled(out.map(::of), of(keepsake), earned.map(::of))) {
            is Keepsakes.Toggled.Out -> Toggled(now.keepsakes.keys(), null)
            is Keepsakes.Toggled.Refused -> Toggled(null, now.why)
        }
    }

    @Test fun `what was set out or put away elsewhere meanwhile still counts`() {
        fun merged(now: String, before: String, look: String) = Keepsakes.merged(now.keys(), before.keys().map(::of), look.keys().map(::of)).joinToString(" ")
        assertEquals("nobody else did anything", "plant mug", merged("cat plant", "cat plant", "plant mug"))
        assertEquals("one more elsewhere comes after yours", "plant mug cat", merged("plant cat", "plant", "plant mug"))
        assertEquals("one put away elsewhere stays away", "mug", merged("", "plant", "plant mug"))
        assertEquals("both set out the same one", "plant mug", merged("plant mug", "plant", "plant mug"))
        assertEquals("one this version doesn't know", "plant quill", merged("quill cat", "cat", "plant"))
        assertEquals("your order counts", "mug plant", merged("plant mug", "plant mug", "mug plant"))
        assertEquals("no more than fit, and yours first", "plant candle mug hourglass globe inkwell trophy", merged("cat tome", "", "plant candle mug hourglass globe inkwell trophy"))
    }
    private fun String.keys() = split(" ").filter { it.isNotEmpty() }

    @Serializable
    data class Standing(val sections: List<String>, val out: List<String>, val spots: Map<String, Spot>)

    @Test fun `which shelf each stands on`() = replay<Standing, List<List<String>>>("keepsakes-standing") { (sections, out, spots) -> Keepsakes.standing(sections, out.map(::of), spots.read()).map { it.keys() } }

    @Serializable
    data class Gaps(val section: String, val tiles: List<List<String>>, val standing: List<String>, val spots: Map<String, Spot>)

    @Test fun `which book each stands before`() = replay<Gaps, List<List<String>>>("keepsake-gaps") { (section, tiles, standing, spots) -> Keepsakes.gaps(section, tiles, standing.map(::of), spots.read()).map { it.keys() } }

    @Serializable
    data class Tile(val id: String? = null, val keepsake: String? = null)

    @Serializable
    data class Place(val out: List<String>, val spots: Map<String, Spot>, val keepsake: String, val section: String, val tiles: List<Tile>, val at: Int)

    @Test fun `where one let go stands`() = replay<Place, Spot?>("keepsake-places") {
        val tiles = it.tiles.map { tile -> tile.id?.let(Keepsakes.Tile::Book) ?: Keepsakes.Tile.Keep(of(tile.keepsake!!)) }
        Keepsakes.placed(it.out.map(::of), it.spots.read(), of(it.keepsake), it.section, tiles, it.at)?.told()
    }

    @Serializable
    data class Move(val spots: Map<String, Spot>, val keepsake: String, val spot: Spot?)

    @Test fun `moving one, or letting it find its own place`() = replay<Move, Map<String, Spot>>("keepsake-moves") { (spots, keepsake, spot) ->
        ShelfLook(spots = spots.read()).moving(of(keepsake), spot?.read()).spots.told()
    }

    @Serializable
    data class Box(val x: Double, val y: Double, val width: Double, val height: Double)

    @Serializable
    data class Over(val tiles: List<Box>, val x: Double, val y: Double)

    @Serializable
    data class Near(val index: Int, val after: Boolean)

    @Test fun `what one is let go beside`() = replay<Over, Near?>("keepsake-nearest") { (tiles, x, y) ->
        Keepsakes.nearest(tiles.map { Keepsakes.Box(it.x, it.y, it.width, it.height) }, x, y)?.let { Near(it.index, it.after) }
    }

    @Test fun `how tall a row of keepsakes alone is`() = replay<List<String>, Double>("keepsake-stands") { Keepsakes.stand(it.map(::of)) }
}
