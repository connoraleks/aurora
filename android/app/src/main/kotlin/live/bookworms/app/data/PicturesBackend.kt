package live.bookworms.app.data

import java.time.ZoneId
import live.bookworms.rules.Moment
import live.bookworms.rules.PictureLook
import live.bookworms.rules.PictureShape
import live.bookworms.rules.WrapMonth

/** Your reading as pictures, drawn from your own books and log. Nothing of them is kept. Days are those of the zone. */
interface PicturesBackend {
    /** A PNG. When there's nothing to draw the refusal says so to the reader. */
    suspend fun picture(moment: Moment, shape: PictureShape, look: PictureLook, zone: ZoneId): ByteArray

    /** The months with anything in them, this one and the eleven before, newest first. */
    suspend fun monthWraps(zone: ZoneId): List<WrapMonth>
}
