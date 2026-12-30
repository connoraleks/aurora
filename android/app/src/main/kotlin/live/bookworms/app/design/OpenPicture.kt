package live.bookworms.app.design

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.graphics.PixelFormat
import android.graphics.PorterDuff
import android.net.Uri
import java.io.IOException

/**
 * A picture picked on this phone, upright and as large as [size] makes it of its own width and
 * height. Null when it can't be opened, or is no picture. What of it is see-through becomes white.
 */
internal fun Context.openPicture(picture: Uri, size: (width: Int, height: Int) -> Pair<Int, Int>): Bitmap? = try {
    ImageDecoder.decodeBitmap(ImageDecoder.createSource(contentResolver, picture)) { decoder, info, _ ->
        // To get at its dots.
        decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        decoder.isMutableRequired = true
        val (width, height) = size(info.size.width, info.size.height)
        if (width < info.size.width || height < info.size.height) decoder.setTargetSize(width.coerceAtLeast(1), height.coerceAtLeast(1))
        decoder.setPostProcessor { canvas ->
            canvas.drawColor(android.graphics.Color.WHITE, PorterDuff.Mode.DST_OVER)
            PixelFormat.OPAQUE
        }
    }
} catch (_: IOException) {
    null
} catch (_: RuntimeException) {
    // An album may refuse, or break in its own way.
    null
}
