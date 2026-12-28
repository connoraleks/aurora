package live.bookworms.trial

import kotlin.math.*

/** The iPhone's page-fold shape (CurlGeometry.swift), number for number. */
class CurlState(val ax: Float, val ay: Float, val nx: Float, val ny: Float, val radius: Float) { fun past(x: Float, y: Float) = (x - ax) * nx + (y - ay) * ny }

object Curl {
    private const val MAX_TILT = 50 * PI.toFloat() / 180
    fun smooth(x: Float): Float { val t = x.coerceIn(0f, 1f); return t * t * (3 - 2 * t) }
    fun state(fingerX: Float, fingerY: Float, grabY: Float, w: Float, h: Float): CurlState {
        val ey = grabY.coerceIn(0f, h); val fx = fingerX.coerceIn(-w, w); val fy = fingerY.coerceIn(-h * 0.25f, h * 1.25f)
        val dx = w - fx; val dy = ey - fy; var distance = hypot(dx, dy)
        val radius = max(0.1f, min(70f, max(24f, w * 0.14f)) * smooth(distance / (w * 0.4f)) * smooth((fx + w) / (w * 0.8f)))
        val PIf = PI.toFloat()
        distance = min(distance, max(0f, 2 * w - PIf * radius))
        val angle = (if (distance < 0.001f) 0f else atan2(dy, max(dx, 0f))).coerceIn(-MAX_TILT, MAX_TILT) * smooth(distance / (w * 0.3f))
        fun curl(a: Float): CurlState { val nx = cos(a); val ny = sin(a); val reach = (distance + PIf * radius) / 2; return CurlState(w - nx * reach, ey - ny * reach, nx, ny, radius) }
        fun attached(s: CurlState) = s.past(0f, 0f) <= 0.001f && s.past(0f, h) <= 0.001f
        curl(angle).let { if (attached(it)) return it }
        var low = 0f; var high = 1f
        repeat(18) { val m = (low + high) / 2; if (attached(curl(angle * m))) low = m else high = m }
        return curl(angle * low)
    }
    fun tapProgress(t: Float) = smooth(t.coerceIn(0f, 1f).pow(0.8f))
    fun releaseProgress(x: Float, speed: Float): Float { val t = x.coerceIn(0f, 1f); val m = speed.coerceIn(0f, 3f); return m * (t * t * t - 2 * t * t + t) + (3 * t * t - 2 * t * t * t) }
    fun releaseDuration(distance: Float, speed: Float) = (1.5f * abs(distance) / max(speed, 2400f)).coerceIn(0.14f, 0.34f)
    fun draggedEdgeX(startX: Float, x: Float, w: Float, endX: Float, turned: Boolean): Float =
        if (turned) (-w + 2 * w * (x - startX) / max(w - startX, w * 0.45f)).coerceIn(-w, w) else (w - 2 * w * (startX - x) / max(startX - endX, (w - endX) * 0.45f)).coerceIn(-w, w)
    fun dragGain(startX: Float, w: Float, endX: Float, turned: Boolean) = 2 * w / (if (turned) max(w - startX, w * 0.45f) else max(startX - endX, (w - endX) * 0.45f))
    fun turnsOver(x: Float, v: Float, w: Float) = if (v < -350) true else if (v > 350) false else (x.coerceIn(-w, w) + w) / 2 < w * 0.5f
}
