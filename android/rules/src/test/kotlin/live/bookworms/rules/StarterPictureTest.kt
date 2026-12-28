package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Test

class StarterPictureTest {
    @Serializable
    data class Picture(val picture: String, val color: String)

    @Test
    fun `starts a new reader with the website's picture`() = replay<String, Picture>("starter-picture") { id ->
        StarterPicture.of(id).let { Picture(it.picture, it.color) }
    }

    @Test
    fun `has every picture and color the website has, in its order`() = replay<String, List<String>>("ready-pictures") {
        if (it == "pictures") StarterPicture.pictures else StarterPicture.colors
    }
}
