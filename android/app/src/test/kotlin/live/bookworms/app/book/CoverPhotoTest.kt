package live.bookworms.app.book

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.pm.ProviderInfo
import android.database.Cursor
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.media.ExifInterface
import android.net.Uri
import android.os.ParcelFileDescriptor
import androidx.compose.foundation.layout.size
import java.io.File
import kotlinx.coroutines.runBlocking
import live.bookworms.app.design.PhonePhotos
import live.bookworms.rules.UploadedCovers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowContentResolver

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class CoverPhotoTest {
    private val context: Context = RuntimeEnvironment.getApplication()
    private val file = File(context.cacheDir, "photo.jpg")

    /** Red on the left, blue on the right. */
    private fun photo(width: Int, height: Int, format: Bitmap.CompressFormat = Bitmap.CompressFormat.JPEG) {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.RED) }
        android.graphics.Canvas(bitmap).drawRect(width / 2f, 0f, width.toFloat(), height.toFloat(), android.graphics.Paint().apply { color = Color.BLUE })
        file.outputStream().use { bitmap.compress(format, 95, it) }
    }

    private fun sent(): Bitmap? = runBlocking { PhonePhotos(context, size = UploadedCovers::fit).open(Uri.fromFile(file)) }?.jpeg?.also { File(context.cacheDir, "sent.jpg").writeBytes(it) }?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }

    private fun near(color: Int, x: Int, y: Int, bitmap: Bitmap) = bitmap.getPixel(x, y).let { maxOf(Math.abs(Color.red(it) - Color.red(color)), Math.abs(Color.blue(it) - Color.blue(color))) < 30 }

    @Test fun `a big photo is made smaller`() {
        photo(4000, 3000)
        assertEquals(1800 to 1350, sent()!!.run { width to height })
    }

    @Test fun `a small one stays as it is, and one far too narrow still has a pixel`() {
        photo(600, 900)
        assertEquals(600 to 900, sent()!!.run { width to height })
        photo(5000, 1)
        assertEquals(1800 to 1, sent()!!.run { width to height })
    }

    @Test fun `one lying on its side stands up, and says nothing of where it was taken`() {
        photo(300, 200)
        ExifInterface(file.path).apply {
            setAttribute(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_ROTATE_90.toString())
            setAttribute(ExifInterface.TAG_GPS_LATITUDE, "52/1,30/1,0/1")
            setAttribute(ExifInterface.TAG_GPS_LATITUDE_REF, "N")
            setAttribute(ExifInterface.TAG_MODEL, "A phone")
            saveAttributes()
        }
        val sent = sent()!!
        assertEquals(200 to 300, sent.width to sent.height)
        assertTrue("What was left is on top", near(Color.RED, 100, 20, sent) && near(Color.BLUE, 100, 280, sent))
        val left = ExifInterface(File(context.cacheDir, "sent.jpg").path)
        assertNull(left.getAttribute(ExifInterface.TAG_GPS_LATITUDE))
        assertNull(left.getAttribute(ExifInterface.TAG_MODEL))
    }

    @Test fun `an album that breaks gives no cover`() {
        val album = object : ContentProvider() {
            override fun onCreate() = true
            override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor = throw IllegalStateException("The album is closed")
            override fun query(uri: Uri, columns: Array<String>?, which: String?, with: Array<String>?, order: String?): Cursor? = null
            override fun getType(uri: Uri) = "image/jpeg"
            override fun insert(uri: Uri, values: ContentValues?): Uri? = null
            override fun delete(uri: Uri, which: String?, with: Array<String>?) = 0
            override fun update(uri: Uri, values: ContentValues?, which: String?, with: Array<String>?) = 0
        }
        album.attachInfo(context, ProviderInfo().apply { authority = "album" })
        ShadowContentResolver.registerProviderInternal("album", album)
        assertNull(runBlocking { PhonePhotos(context, size = UploadedCovers::fit).open(Uri.parse("content://album/1")) })
    }

    @Test fun `what isn't a picture, or isn't there, is no cover`() {
        file.writeText("not a picture")
        assertNull(sent())
        file.delete()
        assertNull(sent())
    }
}
