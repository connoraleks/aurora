package live.bookworms.app.book

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import androidx.compose.runtime.staticCompositionLocalOf
import java.io.ByteArrayOutputStream
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runInterruptible
import live.bookworms.app.design.openPicture
import live.bookworms.rules.UploadedCovers

/** A picture of yours, ready to be sent. */
class CoverPhoto(val jpeg: ByteArray, val image: Bitmap)

fun interface CoverPhotos {
    /** Null when it can't be opened. */
    suspend fun open(picture: Uri): CoverPhoto?
}

/** Others, for a test. */
val LocalCoverPhotos = staticCompositionLocalOf<CoverPhotos?> { null }

/** The pictures on this phone. Only what's to be seen goes along: not where or when one was taken, or with what. */
class PhoneCoverPhotos(private val context: Context) : CoverPhotos {
    override suspend fun open(picture: Uri): CoverPhoto? = runInterruptible(Dispatchers.IO) {
        context.openPicture(picture, UploadedCovers::fit)?.let { image ->
            CoverPhoto(ByteArrayOutputStream().also { image.compress(Bitmap.CompressFormat.JPEG, 88, it) }.toByteArray(), image)
        }
    }
}
