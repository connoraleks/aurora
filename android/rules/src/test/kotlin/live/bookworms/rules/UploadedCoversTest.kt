package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Test

class UploadedCoversTest {
    @Serializable
    data class Asked(val me: String, val bookId: String, val now: Long)

    @Test fun `a picture's name is the one the database expects`() = replay<Asked, String>("cover-path") { UploadedCovers.path(it.me, it.bookId, it.now) }

    @Serializable
    data class Size(val width: Int, val height: Int)

    @Test fun `a big picture is made smaller, never a small one bigger`() = replay<List<Int>, Size>("cover-fit") { (width, height) ->
        UploadedCovers.fit(width, height).let { Size(it.first, it.second) }
    }

    @Serializable
    data class Files(val files: List<String>, val used: List<String?>)

    @Test fun `finds the pictures none of your books use`() = replay<Files, List<String>>("cover-stale") {
        UploadedCovers.stale(it.files, it.used, "https://made-up.supabase.co/storage/v1/object/public/covers/u1/")
    }
}
