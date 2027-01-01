package live.bookworms.app.data

import java.time.ZoneId
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import live.bookworms.rules.Moment
import live.bookworms.rules.MonthWraps
import live.bookworms.rules.PictureLook
import live.bookworms.rules.PictureShape
import live.bookworms.rules.WrapMonth

/** Pictures to share, which the website draws for all three. */
internal class SupabasePictures(private val door: SupabaseDoor, private val website: Website) : PicturesBackend {
    override suspend fun picture(moment: Moment, shape: PictureShape, look: PictureLook, zone: ZoneId): ByteArray = website.picture(
        if (moment is Moment.Quote) "quote-card" else "share-card",
        JsonObject((if (moment is Moment.Quote) said(moment) else asked(moment, zone)) + mapOf("shape" to JsonPrimitive(shape.key), "theme" to JsonPrimitive(look.key))),
    )

    /** A quote is drawn from its words, which may not be saved anywhere. */
    private fun said(quote: Moment.Quote): JsonObject = buildJsonObject {
        put("body", quote.body)
        put("title", quote.title)
        put("author", quote.author)
        put("coverUrl", quote.coverUrl)
    }

    private fun asked(moment: Moment, zone: ZoneId): JsonObject = buildJsonObject {
        put("kind", moment.kind)
        when (moment) {
            is Moment.Finished -> put("bookId", moment.bookId)
            is Moment.Year -> put("year", moment.year)
            is Moment.YearColor -> put("year", moment.year)
            is Moment.Month -> {
                put("month", moment.month)
                putJsonArray("show") { moment.show.forEach { add(it) } }
                put("covers", moment.covers)
            }
            is Moment.Match -> {
                put("friendId", moment.friendId)
                put("named", moment.named)
            }
            is Moment.ClubPick -> put("clubBookId", moment.clubBookId)
            is Moment.ClubFinish -> put("clubBookId", moment.clubBookId)
            is Moment.ClubCard -> put("clubId", moment.clubId)
            is Moment.ClubShowing -> put("clubId", moment.clubId)
            is Moment.LibraryCard -> put("named", moment.named)
            is Moment.CheckoutCard -> put("named", moment.named)
            is Moment.Streak, is Moment.Reading, is Moment.Portrait, is Moment.Quote -> Unit
        }
        // The others go by dates that are already days.
        if (moment !is Moment.Finished && moment !is Moment.Year && moment !is Moment.Match && moment !is Moment.ClubPick && moment !is Moment.ClubFinish && moment !is Moment.ClubShowing) put("tz", zone.id)
    }

    @Serializable
    private class Months(val months: List<WrapMonth> = emptyList())

    override suspend fun monthWraps(zone: ZoneId): List<WrapMonth> = door.asked { MonthWraps.known(door.json.decodeFromJsonElement<Months>(website.get("month-wrap", "tz" to zone.id)).months) }
}
