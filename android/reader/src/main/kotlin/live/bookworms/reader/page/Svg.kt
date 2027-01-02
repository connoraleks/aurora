package live.bookworms.reader.page

import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import kotlin.math.PI
import kotlin.math.min
import kotlin.math.tan
import live.bookworms.reader.book.Xml
import live.bookworms.reader.book.XmlError
import live.bookworms.reader.book.XmlNode
import live.bookworms.reader.css.Length
import live.bookworms.reader.css.Rgba
import live.bookworms.reader.css.Stylesheet

/**
 * A simple drawing: ornaments, rules, dividers. Shapes and paths in plain colors, groups and
 * transforms. One that needs words, pictures inside it or gradients isn't opened, so a page shows
 * nothing rather than half of it.
 */
internal class Svg private constructor(private val root: XmlNode, private val box: RectF?, val width: Float, val height: Float) {
    private class Look(
        val fill: Rgba? = Rgba(0), val stroke: Rgba? = null, val strokeWidth: Float = 1f, val evenOdd: Boolean = false,
        val fillOpacity: Float = 1f, val strokeOpacity: Float = 1f, val hidden: Boolean = false,
    )

    /** In its own size. */
    fun draw(canvas: Canvas) {
        canvas.save()
        if (box != null) {
            val fit = min(width / box.width(), height / box.height())
            canvas.translate((width - box.width() * fit) / 2, (height - box.height() * fit) / 2)
            canvas.scale(fit, fit)
            canvas.translate(-box.left, -box.top)
        }
        draw(root, Look(), canvas)
        canvas.restore()
    }

    private fun draw(node: XmlNode, around: Look, canvas: Canvas) {
        if (node.name in UNSEEN) return
        val said = said(node)
        val look = look(said, around)
        if (look.hidden) return
        val opacity = said["opacity"]?.let(::share) ?: 1f
        val count = canvas.save()
        node.attribute("transform")?.let { canvas.concat(svgTransform(it)) }
        if (opacity < 1) canvas.saveLayerAlpha(null, (opacity * 255).toInt())
        if (node.name in GROUPS) {
            for (child in node.elementChildren) draw(child, look, canvas)
        } else {
            shape(node)?.let { paint(it, look, node.name == "line", canvas) }
        }
        canvas.restoreToCount(count)
    }

    private fun paint(path: Path, look: Look, isLine: Boolean, canvas: Canvas) {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        fun color(color: Rgba, opacity: Float) = color.copy(a = color.a * opacity).argb
        if (!isLine && look.fill != null) {
            path.fillType = if (look.evenOdd) Path.FillType.EVEN_ODD else Path.FillType.WINDING
            paint.color = color(look.fill, look.fillOpacity)
            canvas.drawPath(path, paint)
        }
        if (look.stroke != null && look.strokeWidth > 0) {
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = look.strokeWidth
            paint.color = color(look.stroke, look.strokeOpacity)
            canvas.drawPath(path, paint)
        }
    }

    private fun look(said: Map<String, String>, around: Look) = Look(
        fill = if ("fill" in said) color(said.getValue("fill")) else around.fill,
        stroke = if ("stroke" in said) color(said.getValue("stroke")) else around.stroke,
        strokeWidth = said["stroke-width"]?.let { SvgNumbers(it).number() } ?: around.strokeWidth,
        evenOdd = said["fill-rule"]?.let { it == "evenodd" } ?: around.evenOdd,
        fillOpacity = said["fill-opacity"]?.let(::share) ?: around.fillOpacity,
        strokeOpacity = said["stroke-opacity"]?.let(::share) ?: around.strokeOpacity,
        hidden = around.hidden || said["display"] == "none" || said["visibility"].let { it == "hidden" || it == "collapse" },
    )

    private fun color(value: String): Rgba? = when (value) { "none" -> null; "currentcolor" -> Rgba(0); else -> Rgba.parse(value) }
    private fun share(value: String): Float? = SvgNumbers(value).number()?.coerceIn(0f, 1f)

    private fun shape(node: XmlNode): Path? {
        fun number(name: String) = node.attribute(name)?.let { SvgNumbers(it).number() } ?: 0f
        fun oval(rx: Float, ry: Float) = if (rx <= 0 || ry <= 0) null else Path().apply {
            addOval(number("cx") - rx, number("cy") - ry, number("cx") + rx, number("cy") + ry, Path.Direction.CW)
        }
        return when (node.name) {
            "rect" -> {
                val (width, height) = number("width") to number("height")
                if (width <= 0 || height <= 0) return null
                val (rx, ry) = number("rx") to number("ry")
                Path().apply {
                    addRoundRect(
                        number("x"), number("y"), number("x") + width, number("y") + height,
                        min(if (rx == 0f) ry else rx, width / 2), min(if (ry == 0f) rx else ry, height / 2), Path.Direction.CW,
                    )
                }
            }
            "circle" -> number("r").let { oval(it, it) }
            "ellipse" -> oval(number("rx"), number("ry"))
            "line" -> Path().apply { moveTo(number("x1"), number("y1")); lineTo(number("x2"), number("y2")) }
            "polyline", "polygon" -> {
                val points = SvgNumbers.all(node.attribute("points") ?: "").chunked(2).filter { it.size == 2 }
                if (points.size < 2) return null
                Path().apply {
                    points.forEachIndexed { i, (x, y) -> if (i == 0) moveTo(x, y) else lineTo(x, y) }
                    if (node.name == "polygon") close()
                }
            }
            "path" -> svgPath(node.attribute("d") ?: "")
            else -> null
        }
    }

    companion object {
        private val UNSEEN = setOf("title", "desc", "metadata", "defs", "style")
        private val GROUPS = setOf("g", "svg", "a", "switch")
        private val TOO_MUCH = setOf("text", "image", "use", "foreignobject", "pattern", "lineargradient", "radialgradient", "mask", "clippath", "filter")
        private val LOOKS = setOf("fill", "stroke", "stroke-width", "fill-rule", "opacity", "fill-opacity", "stroke-opacity", "display", "visibility")

        fun isOne(start: ByteArray): Boolean = String(start, 0, min(start.size, 1024)).contains("<svg", ignoreCase = true)

        fun open(data: ByteArray): Svg? {
            val root = try { Xml.parseLenient(data).first { it.name == "svg" } } catch (_: XmlError) { null } ?: return null
            if (!drawable(root)) return null
            val (x, y, w, h) = SvgNumbers.all(root.attribute("viewBox") ?: "").takeIf { it.size == 4 && it[2] > 0 && it[3] > 0 } ?: listOf(0f, 0f, 0f, 0f)
            val box = if (w > 0) RectF(x, y, x + w, y + h) else null
            val width = side(root.attribute("width"))
            val height = side(root.attribute("height"))
            return Svg(
                root, box,
                width ?: if (box == null) 300f else if (height != null) height * w / h else w,
                height ?: if (box == null) 150f else if (width != null) width * h / w else h,
            )
        }

        private fun side(value: String?): Float? = value?.let(Length::parse)?.takeIf { it.unit != Length.Unit.PERCENT && it.value > 0 }?.points(16.0)?.toFloat()

        private fun drawable(node: XmlNode): Boolean {
            if (node.name in UNSEEN) return true
            if (node.name in TOO_MUCH) return false
            val said = said(node)
            return listOf("fill", "stroke").none { said[it]?.startsWith("url(") == true } && node.elementChildren.all(::drawable)
        }

        /** What a node says about its look. Its `style` counts more than its attributes. */
        private fun said(node: XmlNode): Map<String, String> = buildMap {
            for (name in LOOKS) node.attribute(name)?.let { put(name, it.trim().lowercase()) }
            for (d in Stylesheet.declarations(node.attribute("style") ?: "")) if (d.property in LOOKS) put(d.property, d.value.trim().lowercase())
        }
    }
}

private val step = Regex("(matrix|translate|scale|rotate|skewX|skewY)\\s*\\(([^)]*)\\)", RegexOption.IGNORE_CASE)

/** Of several the first is the outermost. */
internal fun svgTransform(text: String): Matrix = Matrix().apply {
    for (found in step.findAll(text)) {
        val v = SvgNumbers.all(found.groupValues[2])
        if (v.isEmpty()) continue
        when (found.groupValues[1].lowercase()) {
            "matrix" -> if (v.size == 6) preConcat(Matrix().apply { setValues(floatArrayOf(v[0], v[2], v[4], v[1], v[3], v[5], 0f, 0f, 1f)) })
            "translate" -> preTranslate(v[0], v.getOrElse(1) { 0f })
            "scale" -> preScale(v[0], v.getOrElse(1) { v[0] })
            "rotate" -> if (v.size == 3) preRotate(v[0], v[1], v[2]) else preRotate(v[0])
            "skewx" -> preSkew(tan(v[0] * PI / 180).toFloat(), 0f)
            "skewy" -> preSkew(0f, tan(v[0] * PI / 180).toFloat())
        }
    }
}
