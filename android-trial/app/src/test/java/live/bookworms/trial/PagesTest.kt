package live.bookworms.trial
import android.graphics.Bitmap
import live.bookworms.trial.engine.*
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.*
import java.io.File
import java.util.Locale

/** Android's real text engine, without a phone. */
@RunWith(RobolectricTestRunner::class) @Config(sdk = [36], manifest = Config.NONE) @GraphicsMode(GraphicsMode.Mode.NATIVE)
class PagesTest {
    private val d = 2.625f; private val f = Frame(1080, 2400, 26 * d, 58 * d, 52 * d, d)
    private fun setter(b: Epub, look: Look, s: Float) = Typesetter(b, Fonts(b, File(System.getProperty("java.io.tmpdir")!!, "f${b.title.hashCode()}").apply { mkdirs() }), look, f.textWidth, f.textHeight, d, s)

    @Test fun everyPageOfBothBooks() {
        for (name in listOf("alice", "moby-dick")) {
            val b = Epub(File("src/main/assets/$name.epub")); val sets = listOf(1f, 1.45f).map { setter(b, Look(), it) }; var pages = 0; var ns = 0L; val problems = ArrayList<String>(); var longest = 0.0
            for (r in b.readingOrder) {
                val dom = b.chapter(r.index); val c = ChapterParser.parse(dom)
                val (a, big) = sets.map { val t = System.nanoTime(); val l = it.lay(c, dom.sheets.flatMap { s -> s.fontFaces }, Locale.US); val u = System.nanoTime() - t; ns += u; longest = maxOf(longest, u / 1e6); l }
                for (l in listOf(a, big)) { problems += problems(l, r.index); pages += l.pages.size }
                for (i in a.pages.indices) if (a.pages[i].pieces.isNotEmpty()) { val at = a.canonicalStart(i); val q = big.pageAt(at); if (at < big.canonicalStart(q) || q + 1 < big.pages.size && at >= big.canonicalStart(q + 1)) problems += "chapter ${r.index}: place $at isn't on page $q when bigger" }
            }
            println("PAGES $name: ${b.readingOrder.size} chapters, $pages pages at two sizes, ${ns / 1_000_000} ms laying out, longest chapter ${longest.toInt()} ms, ${problems.size} wrong ${problems.take(8)}")
            assertEquals(emptyList<String>(), problems)
        }
    }
    private fun problems(l: LaidChapter, chapter: Int): List<String> {
        val out = ArrayList<String>(); var at = 0
        for ((i, p) in l.pages.withIndex()) {
            if (p.start != at) out += "chapter $chapter page $i starts at ${p.start}, not $at"
            for (x in p.pieces) { val y = x.block.layout; at = x.block.start + y.getLineEnd(x.last); if (x.last == y.lineCount - 1) at++
                val bottom = x.y + y.getLineBaseline(x.last) + y.getLineDescent(x.last) - y.getLineTop(x.first); if (bottom > f.textHeight + 1) out += "chapter $chapter page $i runs to $bottom of ${f.textHeight}" }
            if (p.pieces.isNotEmpty() && l.pageAt(l.canonicalStart(i)) != i) out += "chapter $chapter page $i: its place ${l.canonicalStart(i)} opens page ${l.pageAt(l.canonicalStart(i))}"
        }
        return out
    }
    @Test fun pictures() {
        val out = File(System.getenv("DUMP_TO") ?: return)
        for ((name, chapter, page, theme) in listOf(listOf("moby-dick", 7, 0, Theme.PAPER), listOf("moby-dick", 7, 1, Theme.SEPIA), listOf("alice", 0, 6, Theme.NIGHT), listOf("alice", 0, 3, Theme.PAPER))) {
            val b = Epub(File("src/main/assets/$name.epub")); val look = Look().also { it.theme = theme as Theme }; val dom = b.chapter(chapter as Int); val c = ChapterParser.parse(dom)
            val l = setter(b, look, 1f).lay(c, dom.sheets.flatMap { it.fontFaces }, Locale.US); val bmp = Bitmap.createBitmap(f.width, f.height, Bitmap.Config.ARGB_8888)
            drawPage(bmp, l, page as Int, f, look.theme, b.title ?: "", "${page + 1} of ${l.pages.size}"); File(out, "page-$name-$page.png").outputStream().use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
        }
    }
}
