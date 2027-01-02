package live.bookworms.reader.page

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ImageDecoder
import android.media.ExifInterface
import android.util.LruCache
import android.util.SizeF
import java.io.IOException
import java.nio.ByteBuffer
import kotlin.math.min
import kotlin.math.roundToInt
import live.bookworms.reader.book.Book

/** A book's pictures, by their path in it. Any thread may ask. */
interface Pictures {
    /** How big it is by itself: a pixel is a point. Null for one that can't be shown. */
    fun size(href: String): SizeF?

    /** It, no larger than this many pixels. Null when it is damaged. */
    fun bitmap(href: String, width: Int, height: Int): Bitmap?
}

class BookPictures(private val book: Book) : Pictures {
    private val sizes = HashMap<String, SizeF?>()
    private val drawings = HashMap<String, Svg>()
    private val kept = object : LruCache<String, Bitmap>(min(64L shl 20, Runtime.getRuntime().maxMemory() / 8).toInt()) {
        override fun sizeOf(key: String, value: Bitmap) = value.byteCount
    }

    override fun size(href: String): SizeF? = synchronized(sizes) {
        if (href !in sizes) sizes[href] = try { measured(href) } catch (_: IOException) { null }
        sizes[href]
    }

    private fun measured(href: String): SizeF? {
        val start = book.start(href)
        if (Svg.isOne(start)) {
            val drawing = Svg.open(book.data(href)) ?: return null
            drawings[href] = drawing
            return SizeF(drawing.width, drawing.height)
        }
        // A photo can carry more about itself in front of its size than was read.
        return picture(start) ?: picture(book.data(href))
    }

    private fun picture(data: ByteArray): SizeF? {
        val found = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(data, 0, data.size, found)
        if (found.outWidth <= 0 || found.outHeight <= 0) return null
        val (width, height) = found.outWidth.toFloat() to found.outHeight.toFloat()
        return if (found.outMimeType == "image/jpeg" && onItsSide(data)) SizeF(height, width) else SizeF(width, height)
    }

    /** A photo says which way up it is, and is decoded that way. */
    private fun onItsSide(data: ByteArray): Boolean = try {
        ExifInterface(data.inputStream()).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1) in 5..8
    } catch (_: IOException) {
        false
    }

    override fun bitmap(href: String, width: Int, height: Int): Bitmap? {
        val size = size(href) ?: return null
        val key = "$width $height $href"
        kept.get(key)?.let { return it }
        return try {
            val drawing = synchronized(sizes) { drawings[href] }
            if (drawing != null) drawn(drawing, width, height) else decoded(book.data(href), size, width, height)
        } catch (_: IOException) {
            null
        } catch (_: OutOfMemoryError) {
            null
        }?.also { kept.put(key, it) }
    }

    private fun drawn(drawing: Svg, width: Int, height: Int): Bitmap = Bitmap.createBitmap(maxOf(1, width), maxOf(1, height), Bitmap.Config.ARGB_8888).also {
        val canvas = Canvas(it)
        canvas.scale(it.width / drawing.width, it.height / drawing.height)
        drawing.draw(canvas)
    }

    private fun decoded(data: ByteArray, size: SizeF, width: Int, height: Int): Bitmap =
        ImageDecoder.decodeBitmap(ImageDecoder.createSource(ByteBuffer.wrap(data))) { decoder, _, _ ->
            // Never more than it has: what is missing is stretched while drawing.
            val smaller = minOf(1f, maxOf(width / size.width, height / size.height))
            decoder.setTargetSize(maxOf(1, (size.width * smaller).roundToInt()), maxOf(1, (size.height * smaller).roundToInt()))
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            decoder.setOnPartialImageListener { true }
        }
}
