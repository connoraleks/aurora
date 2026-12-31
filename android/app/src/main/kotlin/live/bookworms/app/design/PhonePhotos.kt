package live.bookworms.app.design

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import androidx.compose.runtime.staticCompositionLocalOf
import java.io.ByteArrayOutputStream
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runInterruptible

/** A photo of yours, ready to be sent. */
class PickedPhoto(val jpeg: ByteArray, val image: Bitmap)

fun interface Photos {
    /** Null when it can't be opened. */
    suspend fun open(picture: Uri): PickedPhoto?
}

/** Others, for a test. */
val LocalPhotos = staticCompositionLocalOf<Photos?> { null }

/** The photos on this phone. Only what's to be seen goes along: not where or when one was taken, or with what. */
class PhonePhotos(private val context: Context, private val square: Boolean = false, private val size: (width: Int, height: Int) -> Pair<Int, Int>) : Photos {
    override suspend fun open(picture: Uri): PickedPhoto? = runInterruptible(Dispatchers.IO) {
        context.openPicture(picture, square, size)?.let { image -> PickedPhoto(ByteArrayOutputStream().also { image.compress(Bitmap.CompressFormat.JPEG, 88, it) }.toByteArray(), image) }
    }

    companion object {
        /** To be your picture: the square in its middle, as large as every other one, or as it is when it's smaller. */
        fun square(context: Context) = PhonePhotos(context, square = true) { width, height ->
            val scale = minOf(1.0, PictureFile.SIDE.toDouble() / minOf(width, height))
            (width * scale).roundToInt() to (height * scale).roundToInt()
        }
    }
}
