package live.bookworms.rules

/** A color with how much of it shows. */
data class Tint(val color: String, val alpha: Double = 1.0)

/** Night or Paper. */
enum class Mode { Night, Paper }

/** Where text goes over a color you picked: straight on the page, or on Night's or Paper's cards. */
enum class Place { Night, Paper, Page }

/** A page's plain color, and its menus'. */
data class Plain(val bg: String, val raised: String)

/** The accent in each mode. [page] is for straight on the page of a color you picked; [night] and [paper] are then for its cards. */
data class ResolvedAccent(val night: String, val paper: String, val page: String?)

/** Text and little touches over a color you picked. The numbers are how much of the ink shows. */
data class TextTones(
    val ink: String,
    val muted: Double,
    val faint: Double,
    /** A field's edge, at 3:1. */
    val edge: Double,
    /** How deep chips and fields sink. */
    val sunken: Double,
    /** How strong soft badges are ([AppTheme.softOn]). */
    val soft: Double,
    val success: String,
    val warning: String,
    val danger: String,
    val focus: String,
    val ring: String,
)

/**
 * Your theme across the app: the same rules and results as src/domain/app-theme.ts, which says
 * why each is as it is. Colors are "#rrggbb".
 *
 * Whatever color you pick, text keeps at least 4.5:1 on everything it sits on.
 */
object AppTheme {
    private const val MIN_CONTRAST = 4.5

    private fun hex(color: Long): String = "#%06x".format(color and 0xFFFFFF)

    /** What differs between Night and Paper. */
    private class Side(
        palette: Palette,
        val name: Mode,
        /** The most of a backdrop's color the page takes. */
        val washMax: Double,
        /** The most of your color a see-through card lets in. */
        val cardTintMax: Double,
        /** A washed page's faintest text. */
        val faint: Tint,
        /** Chips and fields: a little darker than what they sit on. */
        val sunken: Tint,
        val soft: Double,
        /** Pure white or black, for a middling color. */
        val strong: String,
        val tones: TextTones,
    ) {
        val bg = hex(palette.bg)
        val raised = hex(palette.surfaceRaised)
        val accentInk = hex(palette.accentInk)
        val cardBase = if (name == Mode.Night) bg else raised
    }

    private val night = Side(
        Tokens.night, Mode.Night, washMax = 0.75, cardTintMax = 0.55, faint = Tint("#f4efe4", 0.76), sunken = Tint("#000000", 0.18), soft = 0.5, strong = "#ffffff",
        tones = TextTones("#f4efe4", 0.84, 0.76, 0.56, 0.18, 0.5, "#99dab3", "#f3c484", "#f8c1b9", "#d5c8ed", "#f28b7d"),
    )
    private val paper = Side(
        Tokens.paper, Mode.Paper, washMax = 0.4, cardTintMax = 0.12, faint = Tint("#514940", 1.0), sunken = Tint("#211d18", 0.06), soft = 0.14, strong = "#000000",
        tones = TextTones("#211d18", 0.84, 0.78, 0.7, 0.06, 0.14, "#205336", "#663f09", "#901c13", "#513f80", "#8a540c"),
    )
    private val glass = Tint("#ffffff", 0.05)

    private fun side(mode: Mode): Side = if (mode == Mode.Night) night else paper

    private val presetAccents = mapOf(
        "cream" to ("#f0b768" to "#8d4121"),
        "rose" to ("#ec8d82" to "#a63f37"),
        "amber" to ("#edb055" to "#8a5510"),
        "sage" to ("#93c4a0" to "#3b6849"),
        "sky" to ("#86b8e2" to "#2c5c85"),
        "lilac" to ("#b7a2e3" to "#5c4791"),
    )

    private val backdropStops = mapOf(
        "library" to listOf("#7a4b26", "#3b2414", "#a0692f"),
        "rain" to listOf("#5f7d95", "#2c3e50", "#8aa3b5"),
        "night" to listOf("#3b3a6b", "#1b1f4a", "#0f1230", "#3a2f6b"),
        "meadow" to listOf("#6f9a5e", "#3e6b4a", "#c4b85e"),
        "sunset" to listOf("#f2a65a", "#d9645a", "#8a4a7a"),
    )

    /** [top] at [alpha] over [under]. */
    private fun mix(under: String, top: String, alpha: Double): String = ColorMath.toHex(ColorMath.mix(ColorMath.rgb(under), ColorMath.rgb(top), alpha))

    private fun mix(under: String, top: Tint): String = mix(under, top.color, top.alpha)

    private fun contrast(a: String, b: String): Double = ColorMath.contrast(ColorMath.rgb(a), ColorMath.rgb(b))

    /** The largest whole percent from [max] down that [reads], as a share. */
    private inline fun most(max: Double, reads: (Double) -> Boolean): Double {
        var step = Math.round(max * 100).toInt()
        while (step > 0 && !reads(step / 100.0)) step--
        return step / 100.0
    }

    /** Whether the faintest text on a washed page reads on [surface]. */
    private fun Side.faintReads(surface: String): Boolean = contrast(mix(surface, faint), surface) >= MIN_CONTRAST

    /** The backdrop color you picked yourself, which the page shows as it is. */
    private fun trueColor(theme: PageTheme): String? = if (theme.backdrop == "custom") theme.backdropColor else null

    /** What a color of your own washes with: a lighter tint, the color, a deeper shade. */
    fun ownStops(color: String): List<String> = listOf(mix(color, "#ffffff", 0.25), color, mix(color, "#000000", 0.35))

    /** A theme's backdrop colors, or null for the app's own glow and Book cover's. */
    fun stops(theme: PageTheme): List<String>? = if (theme.backdrop == "custom") theme.backdropColor?.let(::ownStops) else backdropStops[theme.backdrop]

    /** How much of the app's own colors a page without a color of its own takes. */
    fun glowOpacity(mode: Mode): Double = if (mode == Mode.Night) 0.3 else 0.15

    /** The hardest thing to read on over a page of this color: Night's lightest, Paper's darkest. */
    private fun Side.hardest(page: String): String = if (name == Mode.Paper) mix(page, sunken) else mix(mix(page, glass), glass)

    /** The backdrop's colors, each as strong as its faintest text allows. */
    private fun Side.wash(stops: List<String>): List<String> = stops.map { stop ->
        mix(bg, stop, most(washMax) { faintReads(hardest(mix(bg, stop, it))) })
    }

    /** What the page is filled with, corner to corner. Null for the app's own glow. */
    fun pageColors(theme: PageTheme, mode: Mode): List<String>? =
        trueColor(theme)?.let { listOf(it, it) } ?: stops(theme)?.let { side(mode).wash(it) }

    /** The page's plain background and its menus, where the gradient doesn't reach. */
    fun pagePlain(theme: PageTheme, mode: Mode): Plain {
        val side = side(mode)
        trueColor(theme)?.let { return Plain(it, cardFill(theme, mode) ?: side.raised) }
        val bg = pageColors(theme, mode)?.get(1) ?: return Plain(side.bg, side.raised)
        return Plain(bg, if (mode == Mode.Night) side.hardest(bg) else side.raised)
    }

    /** The accent before it's made readable. */
    fun accentTone(theme: PageTheme, mode: Mode): String {
        if (theme.accent == "custom" && theme.accentColor != null) return theme.accentColor
        val (night, paper) = presetAccents[theme.accent] ?: presetAccents.getValue("cream")
        return if (mode == Mode.Night) night else paper
    }

    /** What cards are filled with, as strong as text allows, or null when they're see-through. */
    fun cardFill(theme: PageTheme, mode: Mode): String? {
        val side = side(mode)
        val own = trueColor(theme)
        return when (theme.cards) {
            "plain" -> side.raised
            "accent" -> side.wash(listOf(accentTone(theme, mode))).first()
            "custom" -> theme.cardColor?.let { side.wash(listOf(it)).first() }
            else -> own?.let { mix(side.cardBase, it, side.cardTint(it)) }
        }
    }

    /** The most of your color a see-through card can let in. */
    private fun Side.cardTint(own: String): Double = most(cardTintMax) { share ->
        val card = mix(cardBase, own, share)
        faintReads(card) && faintReads(mix(card, sunken))
    }

    /**
     * See-through cards over a color you picked: a pane of Night or Paper, and how much of it
     * there is. On that color it comes out as [cardFill]. Null for every other card.
     */
    fun cardPane(theme: PageTheme, mode: Mode): Pair<String, Double>? {
        val own = trueColor(theme)?.takeIf { theme.cards == "match" } ?: return null
        return side(mode).run { cardBase to 1 - cardTint(own) }
    }

    /** True when text needs the firmer tones ([WashedPalette]): the page or its cards are filled with a color. */
    fun isWashed(theme: PageTheme): Boolean =
        stops(theme) != null || theme.cards == "accent" || (theme.cards == "custom" && theme.cardColor != null)

    /** Which mode's text reads on a page of this color, whichever stands out more. */
    fun textMode(color: String): Mode = if (contrast("#ffffff", color) >= contrast("#000000", color)) Mode.Night else Mode.Paper

    /** What's under the text there, over the color [own]. */
    private fun ground(theme: PageTheme, own: String, place: Place): Pair<String, Side> = when (place) {
        Place.Page -> own to side(textMode(own))
        Place.Night -> (cardFill(theme, Mode.Night) ?: night.raised) to night
        Place.Paper -> (cardFill(theme, Mode.Paper) ?: paper.raised) to paper
    }

    /** A soft badge of [color] on [surface]: half of a deep shade under light text, a little of the color under dark. */
    fun softOn(surface: String, color: String, mode: Mode, share: Double = soft(mode)): String = mix(surface, softColor(color, mode), share)

    /** What that badge is drawn in, before any of it shows through. */
    fun softColor(color: String, mode: Mode): String = if (mode == Mode.Night) mix("#000000", color, 0.3) else color

    /** How much of it shows, where text allows it all. */
    fun soft(mode: Mode): Double = side(mode).soft

    /** Everything text sits on in a place over your color, and how strong its fills can be. */
    private class Fills(val side: Side, val surfaces: List<String>, val sunken: Double, val soft: Double)

    private fun fills(theme: PageTheme, own: String, place: Place): Fills {
        val (surface, side) = ground(theme, own, place)
        val soft = most(side.soft) { contrast(side.strong, softOn(surface, side.strong, side.name, it)) >= MIN_CONTRAST }
        val sunken = most(side.sunken.alpha) { contrast(side.strong, mix(surface, side.sunken.color, it)) >= MIN_CONTRAST }
        return Fills(side, listOf(surface, mix(surface, side.sunken.color, sunken)), sunken, soft)
    }

    /**
     * [color] made readable on [surfaces]: the same hue, a percent lighter (Night) or darker
     * (Paper) at a time until it reaches [least] on all of them, and on its own soft badge there.
     */
    private fun fitAccent(color: String, mode: Mode, surfaces: List<String>, least: Double = MIN_CONTRAST, soft: Double? = null): String {
        fun reads(c: String) = surfaces.all { contrast(c, it) >= least && (soft == null || contrast(c, softOn(it, c, mode, soft)) >= least) }
        val (h, s, start) = ColorMath.toHsl(ColorMath.rgb(color))
        var l = start
        var out = color
        repeat(100) {
            if (reads(out)) return out
            l = (l + if (mode == Mode.Night) 0.01 else -0.01).coerceIn(0.0, 1.0)
            out = ColorMath.toHex(ColorMath.fromHsl(h, s, l))
        }
        return out
    }

    /** The text there over a color you picked. Null for every other backdrop, which has [WashedPalette]. */
    fun textTones(theme: PageTheme, place: Place): TextTones? {
        val own = trueColor(theme) ?: return null
        val fills = fills(theme, own, place)
        val mode = fills.side.name
        val start = fills.side.tones
        val ink = if (fills.surfaces.all { contrast(start.ink, it) >= 7 }) start.ink else fills.side.strong
        fun share(from: Double, least: Double): Double {
            var step = Math.round(from * 100).toInt()
            while (step < 100 && fills.surfaces.any { contrast(mix(it, ink, step / 100.0), it) < least }) step = minOf(100, step + 2)
            return step / 100.0
        }
        fun status(color: String) = fitAccent(color, mode, fills.surfaces, soft = fills.soft)
        return TextTones(
            ink = ink,
            muted = share(start.muted, MIN_CONTRAST),
            faint = share(start.faint, MIN_CONTRAST),
            edge = share(start.edge, 3.0),
            sunken = fills.sunken,
            soft = fills.soft,
            success = status(start.success),
            warning = status(start.warning),
            danger = status(start.danger),
            focus = fitAccent(start.focus, mode, fills.surfaces, 3.0),
            ring = fitAccent(start.ring, mode, fills.surfaces, 3.0),
        )
    }

    /** What an accent can sit on over the app's own page or a ready-made theme. */
    private fun accentSurfaces(theme: PageTheme, side: Side): List<String> = buildList {
        add(side.raised)
        add(side.accentInk)
        // Paper's own page too: it's a little darker than its cards.
        if (side.name == Mode.Paper) add(side.hardest(side.bg))
        for (page in pageColors(theme, side.name).orEmpty() + listOfNotNull(cardFill(theme, side.name))) add(side.hardest(page))
    }

    /** The accent to draw with, or null for Cream on the app's own page, where nothing changes. */
    fun resolveAccent(theme: PageTheme): ResolvedAccent? {
        if (theme.accent == "custom" && theme.accentColor == null) return null
        if (theme.accent == "cream" && !isWashed(theme)) return null
        val own = trueColor(theme)
        if (own == null) {
            fun fit(side: Side) = fitAccent(accentTone(theme, side.name), side.name, accentSurfaces(theme, side))
            return ResolvedAccent(fit(night), fit(paper), null)
        }
        fun fit(place: Place): String {
            val fills = fills(theme, own, place)
            val mode = fills.side.name
            return fitAccent(accentTone(theme, mode), mode, listOf(fills.side.accentInk) + fills.surfaces, soft = fills.soft)
        }
        return ResolvedAccent(fit(Place.Night), fit(Place.Paper), fit(Place.Page))
    }

    /** An accent while it's touched, and the end of a progress bar: a little lighter at Night, darker in Paper. */
    fun hover(accent: String, mode: Mode): String = if (mode == Mode.Night) mix(accent, "#ffffff", 0.18) else mix(accent, "#000000", 0.15)

    // What's behind a shelf (ShelfBack)

    /** The light text on a shelf's back, Night or Paper. */
    const val SHELF_INK = "#f4efe4"

    /** The faintest of it, as a share. */
    const val SHELF_FAINT = 0.8

    /** How much of the page the soft shade covers. */
    const val SHELF_HAZE = 0.62

    /** How far apart two colors are, on any of red, green and blue, to be told apart. */
    private const val AT_A_GLANCE = 28

    /** A deep shade of the page's color: pale covers stand out from it, and light text reads. On a page nearly as dark it's a lighter one. */
    fun shelfBack(theme: PageTheme, mode: Mode): String {
        val own = trueColor(theme)
        val color = own ?: stops(theme)?.first() ?: return if (mode == Mode.Night) "#3d3731" else "#4a3f35"
        val page = pageColors(theme, mode)!![1]
        // A color you picked fills the page as it is, so its own lightness counts.
        val side = if (own != null) textMode(own) else mode
        val back = (50..100).asSequence().map { mix(color, "#000000", it / 100.0) }.map { if (side == Mode.Paper) mix(it, "#ffffff", 0.15) else it }.run { firstOrNull { contrast(SHELF_INK, it) >= 7 } ?: last() }
        if (side != Mode.Night || contrast(back, page) >= 1.25) return back
        // As much lighter than the page as the faintest text still reads on.
        val lighter = (14 downTo 0).asSequence().map { mix(page, "#ffffff", it / 100.0) }
        return lighter.firstOrNull { contrast(mix(it, SHELF_INK, SHELF_FAINT), it) >= MIN_CONTRAST } ?: lighter.last()
    }

    /** The soft shade over a theme's page: white or black, as light as [shelfBack] would leave it, so the page's glow comes through. Null on the app's own page. */
    fun shelfHaze(theme: PageTheme, mode: Mode): Tint? {
        val page = pageColors(theme, mode)?.get(1) ?: if (theme.backdrop == "cover") side(mode).bg else return null
        fun light(color: String) = ColorMath.luminance(ColorMath.rgb(color))
        val hazed = light(mix(page, shelfBack(theme, mode), SHELF_HAZE))
        val lighter = hazed > light(page)
        val color = if (lighter) "#ffffff" else "#000000"
        val percent = (0 until 100).firstOrNull { light(mix(page, color, it / 100.0)).let { now -> if (lighter) now >= hazed else now <= hazed } } ?: 100
        return Tint(color, percent / 100.0)
    }

    /** Your cards' color, deep enough for pale covers and light text. The page's own ([shelfBack]) while cards are see-through, or when the two are too alike. */
    fun shelfColor(theme: PageTheme, mode: Mode): String {
        val fromPage = shelfBack(theme, mode)
        val side = side(mode)
        val tone = when (theme.cards) {
            "plain" -> side.raised
            "accent" -> accentTone(theme, mode)
            "custom" -> theme.cardColor
            else -> null
        } ?: return fromPage
        val fill = cardFill(theme, mode) ?: return fromPage
        val back = if (contrast(SHELF_INK, fill) >= 7) fill else (0..100).asSequence().map { mix(tone, "#000000", it / 100.0) }.run { firstOrNull { contrast(SHELF_INK, it) >= 7 } ?: last() }
        return if (alike(back, pageColors(theme, mode)?.get(1) ?: side.bg)) fromPage else back
    }

    private fun alike(a: String, b: String): Boolean {
        val x = ColorMath.rgb(a)
        val y = ColorMath.rgb(b)
        return listOf(x.r - y.r, x.g - y.g, x.b - y.b).all { kotlin.math.abs(it) < AT_A_GLANCE }
    }

    /** True when anything differs from the app's own look. */
    fun isCustomized(theme: PageTheme): Boolean =
        theme.backdrop != "glow" || theme.accent != "cream" || theme.font != "serif" || theme.cards != "match"
}
