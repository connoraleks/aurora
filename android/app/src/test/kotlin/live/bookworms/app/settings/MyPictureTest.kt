package live.bookworms.app.settings

import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.Me
import live.bookworms.rules.Bookplate
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.ProfilePicture
import live.bookworms.rules.ReadyPicture
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.fail
import org.junit.Test

/** Your picture, kept as a file whose name says what it is. */
class MyPictureTest {
    private val service = FakeBackend().apply { me = Me("Sam", "sam") }
    private val told = mutableListOf<String?>()
    private val files = mutableListOf<String?>()
    private val picture = MyPicture(service, { "${it.picture} on ${it.color}".toByteArray() }, { "plate".toByteArray() }, { 7 }) { url, file -> told += url; files += file?.name }
    private val cat = ReadyPicture("cat", "teal")

    @Test fun `each kind is known again by its name`() = runBlocking {
        picture.keep(cat)
        assertEquals(Triple("ready-cat-teal-7.png", "cat on teal", "image/png"), service.picture!!.run { Triple(name, bytes.decodeToString(), type) })
        assertEquals(ProfilePicture.Ready(cat), picture.kind())
        picture.keep(Bookplate(PlateFrame.Round, PlateInk.Navy, PlateMotif.Cat))
        assertEquals("plate", service.picture!!.bytes.decodeToString())
        assertEquals(ProfilePicture.Plate, picture.kind())
        picture.remove()
        assertNull(service.picture)
        assertEquals(ProfilePicture.None, picture.kind())
        assertEquals(3, told.size)
        assertEquals("with the file, to show it at once", listOf("ready-cat-teal-7.png", "bookplate-7.png", null), files)
        assertNull(told.last())
        assertEquals(3, picture.saved.value)
    }

    @Test fun `one that isn't there after a lost answer has failed, and nobody is told`() = runBlocking {
        for (error in listOf(BackendError(504, "timeout", ""), BackendError(null, "offline", ""), BackendError(500, "XX000", "no"))) {
            service.before = { if (it.startsWith("setAvatar")) throw error }
            try {
                picture.keep(cat)
                fail("It should have failed")
            } catch (e: BackendError) {
                assertEquals(error, e)
            }
        }
        assertEquals("a refusal needs no second look", 2, service.asked.count { it == "profile" })
        assertEquals(emptyList<String?>() to 0, told to picture.saved.value)
    }

    @Test fun `taken off after all, it's off`() = runBlocking {
        picture.keep(cat)
        service.after = { throw BackendError(504, "timeout", "") }
        picture.remove()
        assertNull(told.last())
    }
}
