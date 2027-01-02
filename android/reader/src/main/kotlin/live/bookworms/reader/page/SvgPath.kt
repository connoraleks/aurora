package live.bookworms.reader.page

import android.graphics.Path
import android.graphics.PointF
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tan

/** An SVG path's `d`, as far as it can be read: a browser too draws what comes before a mistake. Null when that is nothing. */
internal fun svgPath(d: String): Path? {
    val from = SvgNumbers(d)
    val path = Path()
    var now = PointF()
    var start = PointF()
    // The last curve's second handle, which `s` and `t` mirror.
    var cubic: PointF? = null
    var quad: PointF? = null
    var command: Char? = null
    while (true) {
        command = from.command() ?: command.takeIf { !from.atEnd } ?: break
        val relative = command.isLowerCase()
        fun point(v: FloatArray, i: Int) = if (relative) PointF(now.x + v[i], now.y + v[i + 1]) else PointF(v[i], v[i + 1])
        fun mirrored(handle: PointF?) = handle?.let { PointF(2 * now.x - it.x, 2 * now.y - it.y) } ?: now
        var nextCubic: PointF? = null
        var nextQuad: PointF? = null
        when (command.lowercaseChar()) {
            'm' -> {
                now = point(from.numbers(2) ?: break, 0)
                start = now
                path.moveTo(now.x, now.y)
                command = if (relative) 'l' else 'L' // more pairs are lines
            }
            'l' -> { now = point(from.numbers(2) ?: break, 0); path.lineTo(now.x, now.y) }
            'h' -> { val x = from.number() ?: break; now = PointF(if (relative) now.x + x else x, now.y); path.lineTo(now.x, now.y) }
            'v' -> { val y = from.number() ?: break; now = PointF(now.x, if (relative) now.y + y else y); path.lineTo(now.x, now.y) }
            'c', 's' -> {
                val short = command.lowercaseChar() == 's'
                val v = from.numbers(if (short) 4 else 6) ?: break
                val first = if (short) mirrored(cubic) else point(v, 0)
                val second = point(v, v.size - 4)
                now = point(v, v.size - 2)
                path.cubicTo(first.x, first.y, second.x, second.y, now.x, now.y)
                nextCubic = second
            }
            'q', 't' -> {
                val short = command.lowercaseChar() == 't'
                val v = from.numbers(if (short) 2 else 4) ?: break
                val handle = if (short) mirrored(quad) else point(v, 0)
                now = point(v, v.size - 2)
                path.quadTo(handle.x, handle.y, now.x, now.y)
                nextQuad = handle
            }
            'a' -> {
                val (rx, ry, angle) = from.numbers(3) ?: break
                val large = from.flag() ?: break
                val sweep = from.flag() ?: break
                val end = point(from.numbers(2) ?: break, 0)
                path.arc(now, end, rx, ry, angle, large, sweep)
                now = end
            }
            else -> { path.close(); now = start; command = null }
        }
        cubic = nextCubic
        quad = nextQuad
    }
    return path.takeIf { !it.isEmpty }
}

/** SVG's arc between two points (SVG 1.1, appendix F.6.5), as curves of a quarter turn at most. */
private fun Path.arc(from: PointF, to: PointF, width: Float, height: Float, degrees: Float, large: Boolean, sweep: Boolean) {
    var rx = abs(width.toDouble())
    var ry = abs(height.toDouble())
    if (rx == 0.0 || ry == 0.0 || from == to) return lineTo(to.x, to.y)
    val turned = degrees * PI / 180
    val (c, s) = cos(turned) to sin(turned)
    val dx = (from.x - to.x) / 2.0
    val dy = (from.y - to.y) / 2.0
    val x = c * dx + s * dy
    val y = -s * dx + c * dy
    val small = (x * x) / (rx * rx) + (y * y) / (ry * ry)
    if (small > 1) { rx *= sqrt(small); ry *= sqrt(small) }
    val below = rx * rx * y * y + ry * ry * x * x
    val far = (if (below == 0.0) 0.0 else sqrt(max(0.0, rx * rx * ry * ry - below) / below)) * if (large == sweep) -1 else 1
    val cx = far * rx * y / ry
    val cy = -far * ry * x / rx
    val start = atan2((y - cy) / ry, (x - cx) / rx)
    var turn = atan2((-y - cy) / ry, (-x - cx) / rx) - start
    if (sweep && turn < 0) turn += 2 * PI
    if (!sweep && turn > 0) turn -= 2 * PI
    val middle = PointF((from.x + to.x) / 2, (from.y + to.y) / 2)
    fun placed(u: Double, v: Double) = PointF(
        (c * (cx + rx * u) - s * (cy + ry * v) + middle.x).toFloat(), (s * (cx + rx * u) + c * (cy + ry * v) + middle.y).toFloat(),
    )
    val steps = max(1, ceil(abs(turn) / (PI / 2) - 1e-6).toInt())
    val reach = 4.0 / 3 * tan(turn / steps / 4)
    for (i in 0 until steps) {
        val a = start + turn * i / steps
        val b = start + turn * (i + 1) / steps
        val first = placed(cos(a) - reach * sin(a), sin(a) + reach * cos(a))
        val second = placed(cos(b) + reach * sin(b), sin(b) - reach * cos(b))
        val end = if (i == steps - 1) to else placed(cos(b), sin(b))
        cubicTo(first.x, first.y, second.x, second.y, end.x, end.y)
    }
}
