package live.bookworms.app.library

import android.util.LruCache
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpRect
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.max
import kotlin.math.floor
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.put
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.BackPaint
import live.bookworms.app.design.BookGlow
import live.bookworms.app.design.CoverMirror
import live.bookworms.app.design.EdgeLabel
import live.bookworms.app.design.KeepsakeShade
import live.bookworms.app.design.LocalShelfLook
import live.bookworms.app.design.ShelfFace
import live.bookworms.app.design.ShelfShade
import live.bookworms.app.design.Soft
import live.bookworms.app.design.Theme
import live.bookworms.app.design.ThinName
import live.bookworms.app.design.board
import live.bookworms.app.design.dress
import live.bookworms.app.design.shelfPanel
import live.bookworms.app.design.small
import live.bookworms.app.design.soft
import live.bookworms.app.design.tone
import live.bookworms.app.design.wraps
import live.bookworms.rules.Keepsake
import live.bookworms.rules.Keepsakes
import live.bookworms.rules.Mode
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLabel
import live.bookworms.rules.SpineLayout
import live.bookworms.rules.SpinePalette
import live.bookworms.rules.Spines
import live.bookworms.rules.Stacks

/**
 * What the shelves have to know of their page: how [wide] it is, the board under each row and what's
 * behind it, and the colors of your covers. Sizes are in the whole pixels they're drawn in, so a row
 * of spines that fits by the numbers does.
 */
@Immutable
internal class ShelfRoom(val wide: Dp, private val palettes: Map<String, SpinePalette>, val density: Density, val face: ShelfFace? = null, val back: BackPaint? = null) {
    val columns = coverColumns(wide)
    val gap = coverGap(wide)
    val coverWide: Dp = with(density) { floor(((wide - gap * (columns - 1)) / columns).toPx()).toDp() }
    val coverTall: Dp = whole(coverWide * 1.5f)

    /** How tall a shelf of spines is. */
    val tall: Dp = if (wide < Wide) 150.dp else 190.dp

    fun asWideAs(wide: Dp) = ShelfRoom(wide, palettes, density, face, back)

    fun whole(size: Dp): Dp = with(density) { size.roundToPx().toDp() }

    fun wide(spine: SpineLayout): Dp = whole(tall * spine.width.toFloat())

    /** Its cover's colors, or a cloth of its own until they're known. */
    fun palette(row: ShelfRow): SpinePalette = row.coverUrl?.let(palettes::get) ?: Spines.cloth(row.book.title)

    /** The room over a row of covers. Under a board with labels it's only what the next row's covers and back need; a back also clears the stars under a thin one. */
    fun over(first: Boolean): Dp = when {
        face == null -> 0.dp
        first -> back?.rise ?: 0.dp
        face.edge == ShelfEdge.Labels -> back?.rise ?: 14.dp
        else -> if (back == null) 22.dp else 30.dp
    }

    fun wordsTall(shelf: SectionView): Dp = if (shelf.books.any { it.loan != null }) loanTall else wordsTall(two = shelf.on.any { it is Placed.One && it.standing.year != null })

    /** [LoanWords] on the page under a thin board. */
    private val loanTall: Dp get() = if (face == null || face.edge == ShelfEdge.Labels) 0.dp else max(line * if (density.fontScale >= 1.5f) 3 else 1, 16.dp)

    /** A line of small print as it's drawn: with large text Android grows a line with its letters, not by its own size. */
    private val line: Dp get() = with(density) { Theme.footnote.run { fontSize.toDp() * (lineHeight.value / fontSize.value) } }

    /** How tall the words are on the page under a thin board, [two] lines or one: the same for a whole shelf, so its rows are even. */
    fun wordsTall(two: Boolean): Dp = when (face?.edge) {
        null, ShelfEdge.Labels -> 0.dp
        ShelfEdge.Names -> Theme.footnote.lineHeight.value.dp * face.text * if (face.wraps) 2 else 1
        ShelfEdge.Thin -> max(line, 16.dp) + if (two) line else 0.dp
    }

    fun rowTall(shelf: SectionView, first: Boolean): Dp = over(first) + coverTall + underTall(wordsTall(shelf))

    fun tall(row: CoverRow): Dp = tall(row.stand)
    fun tall(stand: Double?): Dp = stand?.let { whole(coverWide * it.toFloat()) } ?: coverTall

    /** Under a row: nothing is written under keepsakes. */
    fun under(row: CoverRow, words: Dp): Dp = when {
        row.stand == null -> underTall(words)
        face == null -> 22.dp
        face.edge == ShelfEdge.Labels -> face.height
        else -> face.height + UnderBoard
    }

    /** From a cover's foot to the end of its tile. */
    fun underTall(words: Dp): Dp = when (face?.edge) {
        null -> 0.dp
        ShelfEdge.Labels -> face.height
        else -> face.height + UnderBoard + UnderThin + words
    }
}

/** Under a thin board, and between that and the words. */
private val UnderBoard = 2.dp
private val UnderThin = 8.dp

/** How your shelves are built, on a page as wide as it's asked for. */
@Composable
internal fun shelfRoom(palettes: Map<String, SpinePalette>): (wide: Dp) -> ShelfRoom {
    val density = LocalDensity.current
    val look = LocalShelfLook.current
    val tones = Theme.dress.shelf
    return remember(density, look, tones, palettes) {
        val face = ShelfFace.of(look, density.fontScale)
        val back = BackPaint.of(look, tones)
        ({ wide -> ShelfRoom(wide, palettes, density, face, back) })
    }
}

@Composable
internal fun shelfRoom(wide: Dp, palettes: Map<String, SpinePalette>): ShelfRoom = shelfRoom(palettes).let { room -> remember(room, wide) { room(wide) } }

/** Whose cover to draw again: glowing behind the book, or in the glass under it. */
internal data class CoverOf(val title: String, val url: String?)

/** What stands in one place of a row: how much of a cover's place it fills, from its lower left corner, and what glows behind it. A [keepsake] has an outline of its own. */
internal data class Thing(val wide: Float = 1f, val tall: Float = 1f, val glow: CoverOf? = null, val keepsake: Keepsake? = null)

/** A row of covers, and the one [under] it. A row of keepsakes alone [stand]s lower: so many of its widths, and [standUnder] is the same of the one under it. */
internal data class CoverRow(val things: List<Thing>, val under: List<Thing>?, val first: Boolean, val last: Boolean, val stand: Double? = null, val standUnder: Double? = null)

internal fun SectionView.coverRows(columns: Int): List<CoverRow> {
    val rows = stands.map {
        when (it) {
            is Stands.Book -> when (val on = it.placed) {
                is Placed.One -> on.standing.row.let { row -> Thing(glow = if (row.status == "reading") CoverOf(row.book.title, row.coverUrl) else null) }
                is Placed.Stacked -> Thing(Stacks.OUTLINE_WIDE, Stacks.OUTLINE_TALL)
            }
            is Stands.Missing -> Thing()
            is Stands.Keep -> Thing(keepsake = it.keepsake)
        }
    }.chunked(columns)
    val alone = rows.map { row -> row.mapNotNull { it.keepsake }.takeIf { it.size == row.size }?.let(Keepsakes::stand) }
    return rows.mapIndexed { i, row -> CoverRow(row, rows.getOrNull(i + 1), i == 0, i == rows.lastIndex, alone[i], alone.getOrNull(i + 1)) }
}

/**
 * The [index]th thing on a shelf of covers. The first of each row draws the shelf the whole row
 * stands on: the page draws them in order, so it lies behind them all.
 */
@Composable
internal fun OnShelf(rows: List<CoverRow>, index: Int, room: ShelfRoom, words: Dp, content: @Composable () -> Unit) {
    val row = rows[index / room.columns]
    val over = room.over(row.first)
    Box((if (index % room.columns == 0) Modifier.behind(row, room, words) else Modifier).padding(top = over, bottom = if (room.face != null && row.last) 14.dp else 0.dp)) {
        // The grid makes some places a pixel wider than others: here all covers are the same, so they stand on one line.
        Box(Modifier.width(room.coverWide)) { content() }
    }
}

@Composable
private fun Modifier.behind(row: CoverRow, room: ShelfRoom, words: Dp): Modifier {
    val strength = glowStrength()
    val own = glows(row.things, strength > 0)
    val face = room.face
    if (face == null) return if (own.all { it == null }) this else drawBehind { things(row.things, own, room, 0f, room.coverTall, strength) }
    val under = glows(row.under.orEmpty(), strength > 0)
    val night = Theme.colors.mode == Mode.Night
    val over = room.over(row.first)
    val tall = room.tall(row)
    val next = over + tall + room.under(row, words)
    return drawBehind {
        val top = over.toPx()
        val line = top + tall.toPx()
        val whole = room.across(this)
        val paint = room.back
        val wide = Rect(whole.left - ShelfFace.Past.toPx(), 0f, whole.right + ShelfFace.Past.toPx(), 0f)
        // Rows with labels join into one bookcase. On thin boards each has a back of its own, so what's under them stays on the page.
        val joined = face.edge == ShelfEdge.Labels && !row.first
        // Behind its board too, so glass shows it.
        if (paint != null && paint.kind != BackPaint.Kind.Haze) shelfPanel(paint, wide.copy(top = if (joined) 0f else top - paint.rise.toPx(), bottom = line + face.height.toPx()), joined)
        // The upper end of the next row's light, which would otherwise lie on this row's labels.
        row.under?.let { things -> clipRect(-Far, -Far, Far, next.toPx()) { things(things, under, room, next.toPx() + room.over(false).toPx(), room.tall(row.standUnder), strength) } }
        clipRect(-Far, if (row.first) -Far else 0f, Far, Far) { things(row.things, own, room, top, tall, strength) }
        board(face.board, wide.copy(top = line, bottom = line + face.height.toPx()), night)
    }
}

private const val Far = 1e5f

/** The whole row, as its first tile sees it. */
private fun ShelfRoom.across(on: DrawScope): Rect = with(on) { if (layoutDirection == LayoutDirection.Ltr) Rect(0f, 0f, wide.toPx(), 0f) else Rect(size.width - wide.toPx(), 0f, size.width, 0f) }

/** The soft shade around each, then the light of those being read. */
private fun DrawScope.things(things: List<Thing>, glows: List<Soft?>, room: ShelfRoom, top: Float, tall: Dp, strength: Float) {
    val whole = room.across(this)
    val step = (room.coverWide + room.gap).toPx()
    val foot = top + tall.toPx()
    fun place(i: Int, wide: Float = 1f, tall: Float = 1f): Rect {
        val left = if (layoutDirection == LayoutDirection.Ltr) whole.left + i * step else whole.right - i * step - room.coverWide.toPx()
        // What's narrower than a cover stands at the start of its place.
        val from = if (layoutDirection == LayoutDirection.Ltr) left else left + room.coverWide.toPx() * (1 - wide)
        return Rect(from, foot - room.coverTall.toPx() * tall, from + room.coverWide.toPx() * wide, foot)
    }
    val haze = room.back?.takeIf { it.kind == BackPaint.Kind.Haze }?.haze
    if (haze != null) things.forEachIndexed { i, it ->
        if (it.keepsake != null) keepsakeShade(it.keepsake, Offset(place(i).center.x, foot), room.coverWide * Keepsakes.WIDE.toFloat(), haze)
        else soft(ShelfShade.of(DpSize(room.coverWide * it.wide, room.coverTall * it.tall)), place(i, it.wide, it.tall).inflate(ShelfShade.Spread.toPx()), haze.alpha, haze.copy(alpha = 1f))
    }
    glows.forEachIndexed { i, it -> if (it != null) soft(it, place(i).inflate(BookGlow.Spread.toPx()), strength) }
}

private fun DrawScope.keepsakeShade(keepsake: Keepsake, foot: Offset, wide: Dp, haze: Color) {
    val size = Size(wide.toPx(), wide.toPx() * 1.5f)
    soft(KeepsakeShade.of(keepsake, wide), Rect(Offset(foot.x - size.width / 2, foot.y - size.height), size), haze.alpha, haze.copy(alpha = 1f))
}

/** The same behind a row of spines. */
@Composable
internal fun Modifier.spinesBehind(rows: List<List<Piece>>, index: Int, room: ShelfRoom): Modifier {
    val face = room.face ?: return this
    val paint = room.back
    val night = Theme.colors.mode == Mode.Night
    val rise = paint?.rise ?: 0.dp
    val direction = LocalLayoutDirection.current
    val shades = remember(rows, index, room, direction) { if (paint?.kind == BackPaint.Kind.Haze) listOf(room.shade(rows[index], direction), rows.getOrNull(index + 1)?.let { room.shade(it, direction) }) else null }
    return drawBehind {
        val whole = room.across(this)
        val line = (rise + room.tall).toPx()
        val next = line + ShelfFace.Thin.toPx()
        val wide = Rect(whole.left - ShelfFace.Past.toPx(), 0f, whole.right + ShelfFace.Past.toPx(), 0f)
        if (paint != null && shades == null) shelfPanel(paint, wide.copy(bottom = line + ShelfFace.Thin.toPx()), joined = index > 0)
        if (paint != null && shades != null) {
            val up = ShelfShade.Spread.toPx() / 2
            fun at(foot: Float) = Rect(Offset(whole.left, foot - room.tall.toPx() - up), Size(whole.width, room.tall.toPx()))
            fun row(shade: Soft, pieces: List<Piece>, foot: Float) {
                soft(shade, at(foot), paint.haze.alpha, paint.haze.copy(alpha = 1f))
                for ((keep, middle) in room.keepsakes(pieces)) keepsakeShade(keep.keepsake, Offset(if (direction == LayoutDirection.Ltr) whole.left + middle.toPx() else whole.right - middle.toPx(), foot), keep.drawn(room.tall), paint.haze)
            }
            shades[1]?.let { clipRect(-Far, -Far, Far, next) { row(it, rows[index + 1], next + line) } }
            shades[0]?.let { clipRect(-Far, if (index == 0) -Far else 0f, Far, Far) { row(it, rows[index], line) } }
        }
        board(face.board, wide.copy(top = line, bottom = line + ShelfFace.Thin.toPx()), night)
    }
}

/** One outline for the row: its spines stand shoulder to shoulder. */
private fun ShelfRoom.shade(row: List<Piece>, direction: LayoutDirection): Soft {
    var left = whole(AtTheEnds)
    val parts = row.flatMap { piece ->
        val spines = when (piece) {
            is Piece.Book -> listOf(piece.wide to piece.spine.height)
            is Piece.Pile -> piece.spines.map { (_, spine) -> wide(spine) to spine.height }
            is Piece.Gap -> listOf(piece.wide to piece.spine.height)
            is Piece.Keep -> emptyList()
        }
        var at = left
        left += piece.wide + whole(Between)
        spines.map { (wide, height) -> DpRect(at, tall * (1 - height.toFloat()), at + wide, tall).also { at += wide + whole(InStack) } }
    }
    return ShelfShade.of(if (direction == LayoutDirection.Ltr) parts else parts.map { DpRect(wide - it.right, it.top, wide - it.left, it.bottom) }, DpSize(wide, tall))
}

/** Those among a row's spines, and where the middle of each is, from where the row starts. */
private fun ShelfRoom.keepsakes(row: List<Piece>): List<Pair<Piece.Keep, Dp>> {
    var left = whole(AtTheEnds)
    return row.mapNotNull { piece -> (piece as? Piece.Keep)?.let { it to left + it.wide / 2 }.also { left += piece.wide + whole(Between) } }
}

/** How strong the light behind a book is: your theme's "Cover glow". */
@Composable
private fun glowStrength(): Float = Theme.look.run { (when (backdropStyle) { "plain" -> 0f; "calm" -> 0.34f; else -> 0.6f }) * (backdropIntensity / 100f).coerceAtMost(1f) }

private val made = LruCache<CoverOf, Soft>(24)

@Composable
private fun glows(things: List<Thing>, on: Boolean): List<Soft?> {
    val wanted = remember(things, on) { things.map { it.glow.takeIf { on } } }
    val context = LocalContext.current
    val lights by produceState(wanted.map { it?.let(made::get) }, wanted) {
        value = wanted.map { it?.let(made::get) }
        wanted.forEachIndexed { i, cover ->
            if (cover == null || value[i] != null) return@forEachIndexed
            // One that didn't come (no connection, say) glows in its stand-in's color, and is asked for again next time.
            val art = cover.url?.let { small(context, it) }
            val light = withContext(Dispatchers.Default) { BookGlow.of(art ?: tone(cover.title)) }
            if (art != null || cover.url == null) made.put(cover, light)
            value = value.toMutableList().also { it[i] = light }
        }
    }
    return if (lights.size == wanted.size) lights else wanted.map { null }
}

/** What follows a cover on a shelf with a style: its label in the board, or its [words] on the page under a thin one. */
@Composable
internal fun UnderCover(face: ShelfFace, tall: Dp, label: ShelfLabel, count: Int?, mirrored: CoverOf?, /** Its [words] matter more than its name. */ overName: Boolean = false, words: @Composable () -> Unit) {
    val mirror = mirrored?.takeIf { face.mirrors }
    if (face.edge == ShelfEdge.Labels) {
        Box { mirror?.let { CoverMirror(it.title, it.url, face.height) }; EdgeLabel(label, face, whole = count != null) }
    } else {
        Box(Modifier.fillMaxWidth().height(face.height + UnderBoard)) { mirror?.let { CoverMirror(it.title, it.url, face.height) } }
        Column(Modifier.fillMaxWidth().padding(top = UnderThin).height(tall)) { if (face.edge == ShelfEdge.Names && !overName) ThinName(face, label.number, label.title, count) else words() }
    }
}
