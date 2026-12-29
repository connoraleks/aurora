package live.bookworms.rules

import kotlinx.serialization.Serializable

/** A run of a comic, as Metron lists it. */
@Serializable
data class ComicSeries(
    val metronSeriesId: String,
    /** "Saga (2012)": the year keeps two runs of one name apart. */
    val name: String,
    val publisher: String? = null,
    val yearBegan: Int? = null,
    val yearEnd: Int? = null,
    val issueCount: Int? = null,
    val kind: String,
    val seriesType: String? = null,
)

/** One issue, or one collected volume, of a series. */
@Serializable
data class ComicIssue(
    val metronId: String,
    val metronSeriesId: String,
    val seriesName: String,
    val number: String,
    /** Where it sorts. "Annual 1" has no place. */
    val position: Double? = null,
    val title: String,
    val coverUrl: String? = null,
    val publishedYear: Int? = null,
    val storeDate: String? = null,
    val kind: String,
    val pageCount: Int? = null,
    val authors: List<String> = emptyList(),
    val isbn13: String? = null,
)

/** Kinds of comic, and what's said about them (src/domain/comics.ts). */
object Comics {
    const val ISSUE = "issue"
    private const val COLLECTED = "collected"
    private const val GRAPHIC_NOVEL = "graphic_novel"
    private const val MANGA = "manga"
    private val labels = linkedMapOf(
        ISSUE to "Single issue",
        COLLECTED to "Collected edition",
        GRAPHIC_NOVEL to "Graphic novel",
        MANGA to "Manga volume",
    )
    val KINDS = labels.keys.toList()
    private val YEAR = Regex("""\s*\(\d{4}\)\s*$""")

    fun kindLabel(kind: String?): String? = labels[kind]

    /** "#12", "Vol. 3" or "TPB", on a comic's cover. Null for prose. */
    fun label(kind: String?, number: String?): String? {
        val n = number?.trim()?.ifEmpty { null }
        return when (kind) {
            ISSUE -> n?.let { "#${it.removePrefix("#")}" } ?: "Issue"
            COLLECTED -> n?.let { "Vol. $it" } ?: "TPB"
            MANGA -> n?.let { "Vol. $it" } ?: "Manga"
            GRAPHIC_NOVEL -> "GN"
            else -> null
        }
    }

    /** "Saga (2012)" is "Saga". */
    fun seriesTitle(name: String): String = name.replace(YEAR, "").trim().ifEmpty { name }

    /** "issues" or "volumes". */
    fun units(kind: String, count: Int = 0): String = (if (kind == ISSUE) "issue" else "volume") + if (count == 1) "" else "s"

    /** "Image Comics · 2012–2019 · 54 issues" */
    fun seriesLine(series: ComicSeries): String = listOfNotNull(
        series.publisher?.ifEmpty { null },
        series.yearBegan?.let { if (series.yearEnd == it) "$it" else "$it–${series.yearEnd ?: ""}" },
        series.issueCount?.let { "${Words.formatCount(it)} ${units(series.kind, it)}" },
    ).joinToString(" · ")

    /** After a whole series was added, as read or as wanted. */
    fun addedMessage(added: Int, status: String, kind: String): String = when {
        added == 0 -> if (status == "finished") "You'd already read all of these." else "These are all in your library already."
        status == "finished" -> "Marked $added ${units(kind, added)} read."
        else -> "Added $added ${units(kind, added)} to Want to read."
    }

    /** The issues to mark read when catching up to one. */
    fun issuesThrough(issues: List<ComicIssue>, through: Double): List<ComicIssue> = issues.filter { it.position != null && it.position <= through }

    /** Under a collected edition: how much of it you read as single issues. */
    fun collectsReadLine(read: Int, total: Int): String? = when {
        read <= 0 || total <= 0 -> null
        read < total -> "You've read $read of these $total as single issues."
        total == 1 -> "You've read this one as a single issue."
        else -> "You've read all $total of these as single issues."
    }

    /** After adding a collected edition you've read parts of, so it isn't logged twice without noticing. */
    fun collectsAdded(read: Int, total: Int): String? = when {
        read <= 0 || total <= 0 -> null
        read >= total -> "Added. You'd already read all $total issues it collects."
        else -> "Added. You'd already read $read of the $total issues it collects."
    }

    /** "Your World War Hulk HC already has 5 of these.", from the trades of yours that collect them, by issue. */
    fun tradeNote(issues: List<ComicIssue>, inTrades: Map<String, String>): String? {
        val trades = issues.mapNotNull { inTrades[it.metronId] }
        return when (trades.toSet().size) {
            0 -> null
            1 -> "Your ${trades.first()} already has ${trades.size} of these."
            else -> "Trades in your library already have ${trades.size} of these."
        }
    }
}
