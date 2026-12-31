package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

/** The picture people know you by: which kind it is, by its file's name. */
class ProfilePictureTest {
    @Serializable private data class Lists(val pictures: List<Drawing>, val colors: List<Named>)
    @Serializable private data class Drawing(val key: String, val label: String, val color: String)
    @Serializable private data class Named(val key: String, val label: String)

    @Test fun `the drawings there are, and the color each is shown in`() = replay<String, Lists>("picture-lists") { known ->
        val website = known<Lists>("picture-lists").getValue(known)
        // Their names are in the drawings' own file (PictureViewTest).
        Lists(
            StarterPicture.pictures.map { key -> Drawing(key, website.pictures.first { it.key == key }.label, ProfilePicture.shownIn(key).color) },
            StarterPicture.colors.map { key -> website.colors.first { it.key == key } },
        )
    }

    @Serializable private data class Named2(val picture: String?, val color: String?, val now: Long)

    @Test fun `the names of the files`() = replay<Named2, String>("picture-files") {
        val (picture, color) = it
        if (picture != null && color != null) ProfilePicture.fileName(ReadyPicture(picture, color), it.now) else ProfilePicture.plateFileName(it.now)
    }

    @Serializable private data class Kind(val kind: String, val picture: String?, val color: String?, val plateIsPicture: Boolean)

    @Test fun `which kind one is`() = replay<String?, Kind>("picture-kind") { url ->
        val kind = ProfilePicture.of(url)
        val ready = (kind as? ProfilePicture.Ready)?.picture
        val name = when (kind) {
            ProfilePicture.None -> "none"
            ProfilePicture.Photo -> "photo"
            ProfilePicture.Plate -> "bookplate"
            is ProfilePicture.Ready -> "ready"
        }
        Kind(name, ready?.picture, ready?.color, ProfilePicture.plateStandsFor(url))
    }

    @Test fun `a photo's name is when it was picked`() = assertEquals("1767182400000.jpg", ProfilePicture.photoFileName(1767182400000))
}
