package live.bookworms.app.share

import android.app.Activity
import android.content.ClipboardManager
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Intent
import android.content.pm.ProviderInfo
import android.database.Cursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import androidx.core.content.FileProvider
import androidx.core.content.IntentCompat
import java.io.File
import java.io.FileNotFoundException
import java.time.Duration
import kotlinx.coroutines.runBlocking
import live.bookworms.app.design.copyPicture
import live.bookworms.app.design.sharePicture
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.ExternalResource
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf

/** AndroidX remembers where the cache is for as long as the app runs. Here each test has a phone of its own. */
class ForgetsFolders : ExternalResource() {
    override fun before() {
        val known = FileProvider::class.java.declaredFields.single { Map::class.java.isAssignableFrom(it.type) }.apply { isAccessible = true }
        (known.get(null) as MutableMap<*, *>).clear()
    }
}

@RunWith(RobolectricTestRunner::class)
class PictureFilesTest {
    @get:Rule val provider = ForgetsFolders()
    private val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    private val files = PictureFiles(activity)
    private val png = byteArrayOf(1, 2, 3)

    @Test fun `each picture is a file of its own, so one you gave away stays as it was`() = runBlocking {
        val first = files.keep("reading-streak.png", png)
        val second = files.keep("reading-streak.png", byteArrayOf(9))
        assertEquals("reading-streak.png", first.name)
        assertEquals("reading-streak.png", second.name)
        assertArrayEquals(png, first.readBytes())
        assertNotEquals(files.address(first), files.address(second))
        assertArrayEquals(png, activity.contentResolver.openInputStream(files.address(first))!!.use { it.readBytes() })
    }

    @Test fun `yesterday's are cleared away and today's stay`() = runBlocking {
        val old = files.keep("a.png", png)
        val recent = files.keep("b.png", png)
        fun File.age(hours: Long) = parentFile!!.setLastModified(System.currentTimeMillis() - Duration.ofHours(hours).toMillis())
        old.age(25)
        recent.age(23)
        files.keep("c.png", png)
        assertFalse(old.parentFile!!.exists())
        assertTrue(recent.exists())
    }

    @Test fun `other apps are given the picture and the link, to read and no more`() = runBlocking {
        val address = files.address(files.keep("a.png", png))
        assertTrue(activity.sharePicture(address, "https://bookworms.live/books/b1", "Dune, finished, on a picture"))
        val chooser = shadowOf(activity).nextStartedActivity
        assertEquals(Intent.ACTION_CHOOSER, chooser.action)
        val sent = IntentCompat.getParcelableExtra(chooser, Intent.EXTRA_INTENT, Intent::class.java)!!
        assertEquals(Intent.ACTION_SEND, sent.action)
        assertEquals("image/png", sent.type)
        assertEquals(address, IntentCompat.getParcelableExtra(sent, Intent.EXTRA_STREAM, Uri::class.java))
        assertEquals("https://bookworms.live/books/b1", sent.getStringExtra(Intent.EXTRA_TEXT))
        assertEquals("Dune, finished, on a picture", sent.getStringExtra(Intent.EXTRA_TITLE))
        for (intent in listOf(chooser, sent)) {
            assertEquals(address, intent.clipData!!.getItemAt(0).uri)
            assertEquals(Intent.FLAG_GRANT_READ_URI_PERMISSION, intent.flags and (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION))
        }
    }

    @Test fun `a copied one is pasted as a picture`() = runBlocking {
        val address = files.address(files.keep("a.png", png))
        activity.copyPicture(address)
        val copied = activity.getSystemService(ClipboardManager::class.java).primaryClip!!
        assertEquals(address, copied.getItemAt(0).uri)
        assertEquals("image/png", copied.description.getMimeType(0))
    }

    @Test fun `only the pictures' own folder can be handed out, and only when it is`() {
        val provider = activity.packageManager.resolveContentProvider("${activity.packageName}.pictures", 0)!!
        assertFalse(provider.exported)
        assertTrue(provider.grantUriPermissions)
        val secret = File(activity.filesDir, "session").apply { writeText("x") }
        val elsewhere = File(activity.cacheDir, "other").apply { writeText("x") }
        for (file in listOf(secret, elsewhere)) assertTrue(runCatching { files.address(file) }.exceptionOrNull() is IllegalArgumentException)
    }

    @Test fun `in your photos it's whole before anything else sees it`() = runBlocking {
        val album = album()
        assertTrue(files.toPhotos(files.keep("a.png", png)))
        val saved = album.kept.values.single()
        assertEquals("a.png", saved.getAsString(MediaStore.Images.Media.DISPLAY_NAME))
        assertEquals("image/png", saved.getAsString(MediaStore.Images.Media.MIME_TYPE))
        assertEquals("Pictures/Book Worms", saved.getAsString(MediaStore.Images.Media.RELATIVE_PATH))
        assertEquals(0, saved.getAsInteger(MediaStore.Images.Media.IS_PENDING))
        assertEquals("until it was written", 1, album.firstPending)
        assertArrayEquals(png, album.file.readBytes())
    }

    @Test fun `half a picture isn't left in your photos`() = runBlocking {
        val album = album().apply { full = true }
        assertFalse(files.toPhotos(files.keep("a.png", png)))
        assertTrue(album.kept.isEmpty())
    }

    @Test fun `an album that takes nothing is only a no`() = runBlocking {
        album().shut = true
        assertFalse(files.toPhotos(files.keep("a.png", png)))
    }

    @Test fun `what isn't a picture opens as nothing`() = runBlocking {
        assertNull(files.open(File(activity.cacheDir, "gone.png")))
    }

    private fun album(): Album = Robolectric.buildContentProvider(Album::class.java).create(ProviderInfo().apply { authority = MediaStore.AUTHORITY }).get()

    /** The phone's photos. */
    class Album : ContentProvider() {
        val kept = linkedMapOf<Uri, ContentValues>()
        val file: File by lazy { File.createTempFile("album", ".png") }
        var full = false
        var shut = false
        var firstPending: Int? = null

        override fun onCreate() = true
        override fun insert(uri: Uri, values: ContentValues?): Uri? = if (shut) null else Uri.withAppendedPath(uri, "${kept.size + 1}").also {
            kept[it] = ContentValues(values)
            firstPending = values?.getAsInteger(MediaStore.Images.Media.IS_PENDING)
        }

        override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int {
            kept.getValue(uri).putAll(values)
            return 1
        }

        override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = if (kept.remove(uri) != null) 1 else 0
        override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
            if (full) throw FileNotFoundException("no room")
            return ParcelFileDescriptor.open(file, ParcelFileDescriptor.parseMode(mode))
        }

        override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor? = null
        override fun getType(uri: Uri): String = "image/png"
    }
}
