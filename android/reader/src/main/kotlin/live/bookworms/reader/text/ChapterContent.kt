package live.bookworms.reader.text

import live.bookworms.reader.css.ComputedStyle
import live.bookworms.reader.css.Length

/** From [start], [length] characters of the chapter's canonical text. Empty for what the book itself doesn't say. */
data class Stretch(val start: Int, val length: Int) {
    val end: Int get() = start + length
}

/** A picture. [href] is its path in the book. */
data class ImageRef(val href: String, val alt: String?, val width: Length?, val height: Length?)

/**
 * Words with one look. The book's own are as long here as in the canonical text; what is made up
 * (a list's numbers, the gap between a table's cells) has an empty [at].
 */
data class Run(
    val text: String,
    val at: Stretch,
    val style: ComputedStyle,
    /** A path in the book and its "#part", or a web address. */
    val link: String? = null,
    val isNoteRef: Boolean = false,
    val image: ImageRef? = null,
) {
    val isGenerated: Boolean get() = at.length == 0 && text.isNotEmpty()
}

sealed interface BlockKind {
    data object Paragraph : BlockKind
    data class Heading(val level: Int) : BlockKind
    data class ListItem(val marker: String) : BlockKind
    data object Image : BlockKind
    data object Rule : BlockKind
    data object Preformatted : BlockKind
    data object TableRow : BlockKind
}

data class Block(
    val kind: BlockKind,
    /** Its element's look. The left and right margins are those of everything around it, added up. */
    val style: ComputedStyle,
    val runs: List<Run>,
    val at: Stretch,
    val breakBefore: Boolean,
    val breakAfter: Boolean,
    val id: String?,
)

/**
 * A chapter as blocks of words with a look, and its canonical text.
 *
 * Every saved place counts characters of the canonical text, so it comes from the book alone and
 * must stay as it is, here and on the iPhone: the text in `<body>` from top to bottom, white space
 * as one space each (as it is inside `<pre>`), "\n" for a `<br>`, U+FFFC for a picture, and nothing
 * made up. What is hidden and the footnotes count too.
 */
class ChapterContent(
    val index: Int,
    val href: String,
    val canonicalText: String,
    /** What a reader pages through, without footnotes and what is hidden. */
    val blocks: List<Block>,
    val footnotes: Map<String, List<Block>>,
    /** Where each element with an id starts. */
    val anchors: Map<String, Int>,
    val title: String?,
) {
    companion object {
        /** In place of a chapter nobody can read: one sentence and no text of its own, so no place is in it. */
        fun notice(message: String, index: Int, href: String): ChapterContent {
            val none = Stretch(0, 0)
            val block = Block(BlockKind.Paragraph, ComputedStyle.ROOT, listOf(Run(message, none, ComputedStyle.ROOT)), none, false, false, null)
            return ChapterContent(index, href, "", listOf(block), emptyMap(), emptyMap(), null)
        }
    }
}
