package live.bookworms.app.share

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import java.io.File
import java.io.IOException
import java.time.Duration
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext

/**
 * Pictures made to be shared, as files other apps can be handed. Each has a folder of its own: an
 * app that was given one may read it long after, and must find what you gave it.
 */
class PictureFiles(context: Context) {
    private val app = context.applicationContext
    private val folder = File(app.cacheDir, "share-pictures")

    /** Yesterday's are cleared away. */
    @Throws(IOException::class)
    suspend fun keep(name: String, png: ByteArray): File = inTurn {
        val old = System.currentTimeMillis() - Duration.ofDays(1).toMillis()
        folder.listFiles()?.filter { it.lastModified() < old }?.forEach { it.deleteRecursively() }
        val own = File(folder, UUID.randomUUID().toString())
        if (!own.mkdirs()) throw IOException("No room for the picture")
        File(own, name).apply { writeBytes(png) }
    }

    /** For signing out. */
    suspend fun clear() = inTurn {
        folder.deleteRecursively()
        Unit
    }

    /** One at a time, and whoever was stopped while waiting does nothing: signing out stops the drawing, then clears. */
    private suspend fun <T> inTurn(work: () -> T): T = withContext(turns) {
        ensureActive()
        work()
    }

    /** Null when it's gone, or no picture. */
    suspend fun open(file: File): Bitmap? = withContext(Dispatchers.IO) { BitmapFactory.decodeFile(file.path) }

    /** Puts a copy among the phone's photos, which needs no permission. False when that doesn't work, and then nothing is left there. */
    suspend fun toPhotos(file: File): Boolean = withContext(Dispatchers.IO) {
        val album = app.contentResolver
        var entry: Uri? = null
        try {
            // Nothing else sees it until it's whole.
            val about = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, file.name)
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/Book Worms")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val place = album.insert(MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), about) ?: return@withContext false
            entry = place
            val out = album.openOutputStream(place) ?: throw IOException("The album gave no way in")
            out.use { to -> file.inputStream().use { it.copyTo(to) } }
            album.update(place, ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }, null, null)
            true
        } catch (_: Exception) {
            // A full phone, or an album that's not there: phones say it in many ways.
            try {
                entry?.let { album.delete(it, null, null) }
            } catch (_: Exception) {
                // Android clears away what stays unfinished.
            }
            false
        }
    }

    /** What another app is given in place of the file's path. */
    fun address(file: File): Uri = FileProvider.getUriForFile(app, "${app.packageName}.pictures", file)

    private companion object {
        /** For the one folder, whoever writes to it. */
        val turns = Dispatchers.IO.limitedParallelism(1)
    }
}
