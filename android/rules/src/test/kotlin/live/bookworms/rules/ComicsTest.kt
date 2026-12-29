package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ComicsTest {
    @Serializable
    data class Numbered(val kind: String?, val number: String?)

    @Test
    fun `labels an issue like the website`() = replay<Numbered, String?>("comic-labels") { Comics.label(it.kind, it.number) }

    @Serializable
    data class Named(val title: String, val line: String)

    @Test
    fun `describes a series like the website`() = replay<ComicSeries, Named>("comic-series") { Named(Comics.seriesTitle(it.name), Comics.seriesLine(it)) }

    @Serializable
    data class Added(val added: Int, val status: String, val kind: String)

    @Test
    fun `says what was added like the website`() = replay<Added, String>("comic-added") { Comics.addedMessage(it.added, it.status, it.kind) }

    @Serializable
    data class Through(val through: Double, val issues: List<ComicIssue>)

    @Test
    fun `catches up through an issue like the website`() = replay<Through, List<String>>("comic-through") { asked ->
        Comics.issuesThrough(asked.issues, asked.through).map { it.number }
    }

    // The next two are the iPhone's own (ComicSeriesAddTests.swift).
    @Test
    fun `says how much of a trade you've read when it's added`() {
        assertNull(Comics.collectsAdded(read = 0, total = 5))
        assertEquals("Added. You'd already read all 5 issues it collects.", Comics.collectsAdded(read = 5, total = 5))
    }

    @Test
    fun `says which trades already have some of these issues`() {
        val issues = listOf("1", "2").map { ComicIssue(metronId = it, metronSeriesId = "9", seriesName = "World War Hulk (2007)", number = it, title = "World War Hulk #$it", kind = Comics.ISSUE) }
        assertNull(Comics.tradeNote(issues, emptyMap()))
        assertEquals("Your World War Hulk HC already has 2 of these.", Comics.tradeNote(issues, mapOf("1" to "World War Hulk HC", "2" to "World War Hulk HC")))
        assertEquals("Trades in your library already have 2 of these.", Comics.tradeNote(issues, mapOf("1" to "A", "2" to "B")))
    }
}
