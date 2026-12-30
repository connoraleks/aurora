package live.bookworms.app.share

import android.content.ContentProvider
import android.content.ContentValues
import android.content.pm.ProviderInfo
import android.database.Cursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import java.io.File
import java.io.FileNotFoundException
import org.robolectric.Robolectric

internal fun album(): Album = Robolectric.buildContentProvider(Album::class.java).create(ProviderInfo().apply { authority = MediaStore.AUTHORITY }).get()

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
