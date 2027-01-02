package live.bookworms.reader.css

/** A color as plain numbers from 0 to 1. */
data class Rgba(val r: Double, val g: Double, val b: Double, val a: Double = 1.0) {
    constructor(hex: Int, alpha: Double = 1.0) : this((hex shr 16 and 0xFF) / 255.0, (hex shr 8 and 0xFF) / 255.0, (hex and 0xFF) / 255.0, alpha)

    /** How light it is, 0 (black) to 1 (white). */
    val luminance: Double get() = 0.2126 * r + 0.7152 * g + 0.0722 * b

    /** This one, moved this share of the way towards [other]. */
    fun mixed(other: Rgba, amount: Double) = Rgba(r + (other.r - r) * amount, g + (other.g - g) * amount, b + (other.b - b) * amount, a)

    /** As Android counts colors. */
    val argb: Int get() = (part(a) shl 24) or (part(r) shl 16) or (part(g) shl 8) or part(b)
    private fun part(value: Double) = (value * 255 + 0.5).toInt().coerceIn(0, 255)

    companion object {
        fun parse(text: String): Rgba? {
            val s = text.trim().lowercase()
            if (s == "transparent") return Rgba(0.0, 0.0, 0.0, 0.0)
            if (s.startsWith("#")) return hex(s.substring(1))
            if (s.startsWith("rgb") && '(' in s && s.lastIndexOf(')') > s.indexOf('(')) {
                val parts = s.substring(s.indexOf('(') + 1, s.lastIndexOf(')')).split(',', '/', ' ').map { it.trim() }.filter { it.isNotEmpty() }
                if (parts.size < 3) return null
                fun channel(part: String) = if (part.endsWith("%")) part.dropLast(1).cssNumber()?.div(100) else part.cssNumber()?.div(255)
                val (r, g, b) = parts.take(3).map { (channel(it) ?: return null).coerceIn(0.0, 1.0) }
                val a = parts.getOrNull(3)?.let { if (it.endsWith("%")) (it.dropLast(1).cssNumber() ?: 100.0) / 100 else it.cssNumber() ?: 1.0 } ?: 1.0
                return Rgba(r, g, b, a.coerceIn(0.0, 1.0))
            }
            return named[s]?.let { Rgba(it) }
        }

        private fun hex(digits: String): Rgba? {
            if (!digits.all { it in '0'..'9' || it in 'a'..'f' }) return null
            val full = when (digits.length) {
                3, 4 -> digits.map { "$it$it" }.joinToString("")
                6, 8 -> digits
                else -> return null
            }
            return Rgba(full.take(6).toInt(16), if (full.length == 8) full.substring(6).toInt(16) / 255.0 else 1.0)
        }

        private const val NAMES = """
            aliceblue F0F8FF antiquewhite FAEBD7 aqua 00FFFF aquamarine 7FFFD4 azure F0FFFF beige F5F5DC bisque FFE4C4 black 000000 blanchedalmond FFEBCD
            blue 0000FF blueviolet 8A2BE2 brown A52A2A burlywood DEB887 cadetblue 5F9EA0 chartreuse 7FFF00 chocolate D2691E coral FF7F50 cornflowerblue 6495ED
            cornsilk FFF8DC crimson DC143C cyan 00FFFF darkblue 00008B darkcyan 008B8B darkgoldenrod B8860B darkgray A9A9A9 darkgreen 006400 darkgrey A9A9A9
            darkkhaki BDB76B darkmagenta 8B008B darkolivegreen 556B2F darkorange FF8C00 darkorchid 9932CC darkred 8B0000 darksalmon E9967A darkseagreen 8FBC8F
            darkslateblue 483D8B darkslategray 2F4F4F darkslategrey 2F4F4F darkturquoise 00CED1 darkviolet 9400D3 deeppink FF1493 deepskyblue 00BFFF
            dimgray 696969 dimgrey 696969 dodgerblue 1E90FF firebrick B22222 floralwhite FFFAF0 forestgreen 228B22 fuchsia FF00FF gainsboro DCDCDC
            ghostwhite F8F8FF gold FFD700 goldenrod DAA520 gray 808080 green 008000 greenyellow ADFF2F grey 808080 honeydew F0FFF0 hotpink FF69B4 indianred CD5C5C
            indigo 4B0082 ivory FFFFF0 khaki F0E68C lavender E6E6FA lavenderblush FFF0F5 lawngreen 7CFC00 lemonchiffon FFFACD lightblue ADD8E6 lightcoral F08080
            lightcyan E0FFFF lightgoldenrodyellow FAFAD2 lightgray D3D3D3 lightgreen 90EE90 lightgrey D3D3D3 lightpink FFB6C1 lightsalmon FFA07A
            lightseagreen 20B2AA lightskyblue 87CEFA lightslategray 778899 lightslategrey 778899 lightsteelblue B0C4DE lightyellow FFFFE0 lime 00FF00
            limegreen 32CD32 linen FAF0E6 magenta FF00FF maroon 800000 mediumaquamarine 66CDAA mediumblue 0000CD mediumorchid BA55D3 mediumpurple 9370DB
            mediumseagreen 3CB371 mediumslateblue 7B68EE mediumspringgreen 00FA9A mediumturquoise 48D1CC mediumvioletred C71585 midnightblue 191970
            mintcream F5FFFA mistyrose FFE4E1 moccasin FFE4B5 navajowhite FFDEAD navy 000080 oldlace FDF5E6 olive 808000 olivedrab 6B8E23 orange FFA500
            orangered FF4500 orchid DA70D6 palegoldenrod EEE8AA palegreen 98FB98 paleturquoise AFEEEE palevioletred DB7093 papayawhip FFEFD5 peachpuff FFDAB9
            peru CD853F pink FFC0CB plum DDA0DD powderblue B0E0E6 purple 800080 rebeccapurple 663399 red FF0000 rosybrown BC8F8F royalblue 4169E1
            saddlebrown 8B4513 salmon FA8072 sandybrown F4A460 seagreen 2E8B57 seashell FFF5EE sienna A0522D silver C0C0C0 skyblue 87CEEB slateblue 6A5ACD
            slategray 708090 slategrey 708090 snow FFFAFA springgreen 00FF7F steelblue 4682B4 tan D2B48C teal 008080 thistle D8BFD8 tomato FF6347 turquoise 40E0D0
            violet EE82EE wheat F5DEB3 white FFFFFF whitesmoke F5F5F5 yellow FFFF00 yellowgreen 9ACD32
        """
        private val named: Map<String, Int> = NAMES.trim().split(Regex("\\s+")).chunked(2).associate { (name, hex) -> name to hex.toInt(16) }
    }
}
