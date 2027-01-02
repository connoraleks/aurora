package live.bookworms.reader

import android.graphics.Bitmap
import android.graphics.Color
import android.util.SizeF
import live.bookworms.reader.book.ChapterDom
import live.bookworms.reader.book.Resource
import live.bookworms.reader.book.Xml
import live.bookworms.reader.css.Stylesheet
import live.bookworms.reader.page.Fonts
import live.bookworms.reader.page.Pictures
import live.bookworms.reader.page.TextStyle
import live.bookworms.reader.page.Typesetter
import live.bookworms.reader.text.ChapterContent
import live.bookworms.reader.text.ChapterParser

fun chapter(body: String, css: String = ""): ChapterContent {
    val root = Xml.parse("<html xmlns:epub='http://www.idpf.org/2007/ops'><head><title>T</title></head><body>$body</body></html>")
    return ChapterParser.parse(ChapterDom(Resource(0, "OEBPS/c.xhtml", "application/xhtml+xml", true), root, listOf(Stylesheet.parse(css, "OEBPS/c.xhtml"))))
}

/** Every picture of the book is a red one of this size. */
class RedPictures(private val width: Float, private val height: Float) : Pictures {
    override fun size(href: String) = SizeF(width, height)
    override fun bitmap(href: String, width: Int, height: Int): Bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.RED) }
}

fun typesetter(style: TextStyle = TextStyle(), pictures: Pictures? = null, density: Float = 1f) = Typesetter(style, density, Fonts(null), pictures)
