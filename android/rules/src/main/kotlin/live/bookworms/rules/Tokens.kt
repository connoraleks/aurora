// Made from src/design/tokens.ts by `npm run tokens`. Don't edit this file by hand: change that
// one and run the command. The website's tests fail when the two differ.

package live.bookworms.rules

/** The app's own colors in Night or Paper, each as 0xAARRGGBB. */
data class Palette(
    val bg: Long,
    val surface: Long,
    val surfaceRaised: Long,
    val surfaceSunken: Long,
    val line: Long,
    val lineStrong: Long,
    val fieldEdge: Long,
    val primary: Long,
    val primaryInk: Long,
    val ink: Long,
    val inkMuted: Long,
    val inkFaint: Long,
    val accent: Long,
    val accentHover: Long,
    val accentInk: Long,
    val accentSoft: Long,
    val success: Long,
    val warning: Long,
    val danger: Long,
    val focus: Long,
    val glow: List<Long>,
)

/** Text, fields and chips on a page filled with a theme's color. */
data class WashedPalette(
    val surfaceSunken: Long,
    val fieldEdge: Long,
    val inkMuted: Long,
    val inkFaint: Long,
    val success: Long,
    val warning: Long,
    val danger: Long,
    val focus: Long,
)

/** What changes when somebody asks their phone for more contrast. */
data class HighContrastPalette(
    val line: Long,
    val lineStrong: Long,
    val fieldEdge: Long,
    val inkMuted: Long,
    val inkFaint: Long,
)

object Tokens {
    val night = Palette(
        bg = 0xFF0E0C0B,
        surface = 0x0DFFFFFF,
        surfaceRaised = 0xFF1B1816,
        surfaceSunken = 0x12FFFFFF,
        line = 0x1AFFFFFF,
        lineStrong = 0x33FFFFFF,
        fieldEdge = 0x57FFFFFF,
        primary = 0xFFF4EFE4,
        primaryInk = 0xFF1D1611,
        ink = 0xFFF4EFE4,
        inkMuted = 0xA8F4EFE4,
        inkFaint = 0x8FF4EFE4,
        accent = 0xFFF0B768,
        accentHover = 0xFFF5C787,
        accentInk = 0xFF1D1611,
        accentSoft = 0x24F0B768,
        success = 0xFF7FD0A0,
        warning = 0xFFF0B768,
        danger = 0xFFF28B7D,
        focus = 0xFFB8A2E0,
        glow = listOf(0xFF7A3B2A, 0xFF3B3A6B, 0xFF6B4A1F),
    )
    val paper = Palette(
        bg = 0xFFE6DBC9,
        surface = 0xB8EFE7D8,
        surfaceRaised = 0xFFEFE7D8,
        surfaceSunken = 0x0F211D18,
        line = 0x1A211D18,
        lineStrong = 0x33211D18,
        fieldEdge = 0x85211D18,
        primary = 0xFF211D18,
        primaryInk = 0xFFF7F3EC,
        ink = 0xFF211D18,
        inkMuted = 0xFF514941,
        inkFaint = 0xFF5E564D,
        accent = 0xFF8D4121,
        accentHover = 0xFF79371B,
        accentInk = 0xFFFFFAF5,
        accentSoft = 0xFFE6D0BC,
        success = 0xFF25623F,
        warning = 0xFF7C4C0B,
        danger = 0xFFAB2117,
        focus = 0xFF7B5EA7,
        glow = listOf(0xFFF2B48F, 0xFFC9B8E8, 0xFFF3D08F),
    )
    val washedNight = WashedPalette(
        surfaceSunken = 0x2E000000,
        fieldEdge = 0x8FFFFFFF,
        inkMuted = 0xD6F4EFE4,
        inkFaint = 0xC2F4EFE4,
        success = 0xFF99DAB3,
        warning = 0xFFF3C484,
        danger = 0xFFF8C1B9,
        focus = 0xFFD5C8ED,
    )
    val washedPaper = WashedPalette(
        surfaceSunken = 0x0F211D18,
        fieldEdge = 0xB3211D18,
        inkMuted = 0xFF453D35,
        inkFaint = 0xFF514940,
        success = 0xFF205336,
        warning = 0xFF663F09,
        danger = 0xFF901C13,
        focus = 0xFF513F80,
    )
    val highContrastNight = HighContrastPalette(
        line = 0x5CFFFFFF,
        lineStrong = 0x8FFFFFFF,
        fieldEdge = 0x8FFFFFFF,
        inkMuted = 0xD6F4EFE4,
        inkFaint = 0xC2F4EFE4,
    )
    val highContrastPaper = HighContrastPalette(
        line = 0x80211D18,
        lineStrong = 0xB3211D18,
        fieldEdge = 0xB3211D18,
        inkMuted = 0xFF453D35,
        inkFaint = 0xFF4A423A,
    )

    /** The brand's gradient, and Paper's with its deeper start. */
    val aurora = listOf(0xFFE8A44A, 0xFFD9645A, 0xFF7B5EA7)
    val auroraPaper = listOf(0xFFA86D1C, 0xFFD9645A, 0xFF7B5EA7)

    /** The metals of a stamp, bronze, silver and gold, where the light catches them and where it doesn't reach. */
    val stamp = listOf(0xFFC98A5A, 0xFFC9C4BB, 0xFFE8C26A)
    val stampLight = listOf(0xFFEFC3A0, 0xFFF3F2EE, 0xFFF9E5AD)
    val stampDark = listOf(0xFF93592F, 0xFF8F8D88, 0xFFAB7D2C)
}
