package live.bookworms.trial

import android.content.Context
import android.graphics.Bitmap
import android.opengl.GLES30
import android.opengl.GLSurfaceView
import android.opengl.GLUtils
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.*
import live.bookworms.trial.engine.*
import java.io.File
import java.nio.*
import java.util.Locale
import java.util.concurrent.Executors
import javax.microedition.khronos.egl.EGL10
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.egl.EGLDisplay
import javax.microedition.khronos.opengles.GL10
import kotlin.math.*

data class Spot(val chapter: Int, val page: Int)

/** One book, one page at a time. Pages are drawn by Android's own text engine; OpenGL shows them and bends the turning one. */
class ReaderView(context: Context, val name: String, private val start: (ReaderView) -> Unit) : GLSurfaceView(context), GLSurfaceView.Renderer {
    private val density = resources.displayMetrics.density
    private val work = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    val look = Look()
    private var book: Epub? = null
    private var progress: BookProgress? = null
    private lateinit var fonts: Fonts
    private var frame: Frame? = null
    var textScale = 1f; private set
    private val chapters = HashMap<Int, LaidChapter>()
    @Volatile var spot = Spot(0, 0); private set
    var onMoved: ((String) -> Unit)? = null

    // What the GL thread shows.
    private class Turn(val front: Spot, val under: Spot, val forward: Boolean, val kind: String) {
        @Volatile var x = 0f; @Volatile var y = 0f; var grabY = 0f; var downX = 0f; var downY = 0f
        var fromX = 0f; var toX = 0f; var fromY = 0f; var toY = 0f; var arc = 0f; var duration = 0f; var speed = -1f; @Volatile var begun = 0L; @Volatile var moving = false; var over = false
        val times = ArrayList<Long>(); var drawNs = 0L; var asked = System.nanoTime(); var first = 0L
    }
    @Volatile private var turn: Turn? = null
    @Volatile private var frozen: CurlState? = null
    private val textures = HashMap<Pair<Spot, Int>, Int>()
    @Volatile private var version = 0

    init {
        setEGLContextClientVersion(3)
        setEGLConfigChooser(object : EGLConfigChooser {
            override fun chooseConfig(egl: EGL10, d: EGLDisplay): EGLConfig {
                for (samples in intArrayOf(4, 0)) {
                    val out = arrayOfNulls<EGLConfig>(1); val n = IntArray(1)
                    egl.eglChooseConfig(d, intArrayOf(EGL10.EGL_RED_SIZE, 8, EGL10.EGL_GREEN_SIZE, 8, EGL10.EGL_BLUE_SIZE, 8, EGL10.EGL_DEPTH_SIZE, 16, EGL10.EGL_RENDERABLE_TYPE, 0x40, EGL10.EGL_SAMPLES, samples, EGL10.EGL_NONE), out, 1, n)
                    if (n[0] > 0) return out[0]!!
                }
                error("no OpenGL ES 3")
            }
        })
        preserveEGLContextOnPause = true
        setRenderer(this); renderMode = RENDERMODE_WHEN_DIRTY
    }

    // MARK: the book

    private fun ms(from: Long) = (System.nanoTime() - from) / 1e6
    override fun onSizeChanged(w: Int, h: Int, ow: Int, oh: Int) {
        super.onSizeChanged(w, h, ow, oh)
        frame = Frame(w, h, 26 * density, 58 * density, 52 * density, density)
        work.execute {
            if (book == null) {
                val t = System.nanoTime(); val file = File(context.cacheDir, "$name.epub")
                context.assets.open("$name.epub").use { i -> file.outputStream().use { i.copyTo(it) } }
                val b = Epub(file); book = b; fonts = Fonts(b, context.cacheDir); Log.i(TAG, "opened $name: ${b.title} by ${b.authors}, ${b.readingOrder.size} chapters in ${"%.0f".format(ms(t))} ms")
                chapters.clear(); main.post { start(this) }
            } else { chapters.clear(); refresh() }
        }
    }

    private fun chapter(i: Int): LaidChapter = chapters.getOrPut(i) {
        val t = System.nanoTime(); val b = book!!; val f = frame!!
        val dom = b.chapter(i); val content = ChapterParser.parse(dom); val parsed = ms(t)
        val laid = Typesetter(b, fonts, look, f.textWidth, f.textHeight, density, textScale).lay(content, dom.sheets.flatMap { it.fontFaces }, Locale.US)
        Log.i(TAG, "chapter $i (${content.title}): ${content.canonicalText.length} characters, ${laid.pages.size} pages, read ${"%.0f".format(parsed)} ms, laid out ${"%.0f".format(ms(t) - parsed)} ms")
        laid
    }
    private fun next(s: Spot): Spot? = if (s.page + 1 < chapter(s.chapter).pages.size) Spot(s.chapter, s.page + 1) else if (s.chapter + 1 < book!!.readingOrder.size) Spot(s.chapter + 1, 0) else null
    private fun previous(s: Spot): Spot? = if (s.page > 0) Spot(s.chapter, s.page - 1) else if (s.chapter > 0) Spot(s.chapter - 1, chapter(s.chapter - 1).pages.size - 1) else null

    fun position(): Position { val c = chapters[spot.chapter] ?: return Position(spot.chapter, 0); return Position(spot.chapter, c.canonicalStart(spot.page), book!!.readingOrder[spot.chapter].href) }

    fun go(p: Position) = work.execute { spot = Spot(p.index, chapter(p.index).pageAt(p.offset)); refresh() }
    fun setTheme(t: Theme) { look.theme = t; work.execute { refresh() } }
    fun setTextScale(s: Float) = work.execute { val p = position(); textScale = s; chapters.clear(); spot = Spot(p.index, chapter(p.index).pageAt(p.offset)); refresh(); Log.i(TAG, "text size $s keeps the place: was ${p.offset}, page now holds ${position().offset} on") }

    /** Lays out every chapter at two text sizes and checks the pages: all text, in order, once, inside the page, and the same place at both sizes. */
    fun check(limitMs: Long) = work.execute {
        val b = book!!; val f = frame!!; val t = System.nanoTime(); var pages = 0; var wrong = 0; var done = 0; var layMs = 0.0
        for (r in b.readingOrder) {
            if (ms(t) > limitMs) break
            val dom = b.chapter(r.index); val c = ChapterParser.parse(dom); val u = System.nanoTime()
            val (a, big) = listOf(1f, 1.45f).map { Typesetter(b, fonts, look, f.textWidth, f.textHeight, density, it).lay(c, dom.sheets.flatMap { it.fontFaces }, Locale.US) }; layMs += ms(u)
            for (l in listOf(a, big)) {
                var at = 0
                for ((i, p) in l.pages.withIndex()) {
                    if (p.start != at) { wrong++; Log.w(TAG, "chapter ${r.index} page $i starts at ${p.start}, not $at") }
                    for (x in p.pieces) { at = x.block.start + x.block.layout.getLineEnd(x.last); if (x.last == x.block.layout.lineCount - 1) at++
                        val bottom = x.y + x.block.layout.run { getLineBaseline(x.last) + getLineDescent(x.last) - getLineTop(x.first) }; if (bottom > f.textHeight + 1) { wrong++; Log.w(TAG, "chapter ${r.index} page $i runs to $bottom of ${f.textHeight}") } }
                    if (l.pageAt(l.canonicalStart(i)) != i && p.pieces.isNotEmpty()) { wrong++; Log.w(TAG, "chapter ${r.index} page $i: its place opens page ${l.pageAt(l.canonicalStart(i))}") }
                }
                pages += l.pages.size
            }
            for (i in a.pages.indices) { val place = a.canonicalStart(i); val q = big.pageAt(place); val from = big.canonicalStart(q); val to = if (q + 1 < big.pages.size) big.canonicalStart(q + 1) else Int.MAX_VALUE; if (a.pages[i].pieces.isNotEmpty() && (place < from || place >= to)) { wrong++; Log.w(TAG, "chapter ${r.index}: place $place isn't on page $q at the bigger size") } }
            done++
        }
        Log.i(TAG, "CHECK $name: $done of ${b.readingOrder.size} chapters, $pages pages at two sizes, $wrong wrong, ${"%.0f".format(layMs)} ms laying out")
    }

    /** Draws this page and its neighbors, and shows this one. Runs on the work thread. */
    private fun refresh() {
        version++; prepare(spot); requestRender()
        report(); neighbors()
    }
    private fun report() {
        val p = position(); val pr = progress
        main.post { onMoved?.invoke(p.encode() + (pr?.let { "  %.2f%%".format(it.percent(p)) } ?: "")) }
    }
    @Volatile private var near: Pair<Spot?, Spot?> = null to null
    @Volatile private var nearTo: Spot? = null
    private fun neighbors() {
        val v = version; val s = spot
        val n = next(s); val p = previous(s); n?.let { prepare(it) }; p?.let { prepare(it) }; near = p to n; nearTo = s
        made.removeAll { it.second != v || it.first !in listOf(s, n, p) } // what the next line lets go of has to be drawn again
        queueEvent { for (k in textures.keys.toList()) if (k.second != v || k.first !in listOf(s, n, p)) GLES30.glDeleteTextures(1, intArrayOf(textures.remove(k)!!), 0) }
        if (progress == null) {
            val t = System.nanoTime(); val b = book!!
            progress = BookProgress(b.readingOrder.map { ChapterParser.canonicalLength(b.chapter(it.index)) }); Log.i(TAG, "counted the whole book: ${progress!!.total} characters in ${"%.0f".format(ms(t))} ms"); version++; prepare(s); requestRender(); report(); neighbors()
        }
    }
    private val made = HashSet<Pair<Spot, Int>>()
    private fun prepare(s: Spot) {
        val key = s to version; if (!made.add(key)) return
        made.removeAll { it.second != version }
        val f = frame!!; val c = chapter(s.chapter); val t = System.nanoTime()
        val bmp = Bitmap.createBitmap(f.width, f.height, Bitmap.Config.ARGB_8888)
        val percent = progress?.let { "%.0f%%".format(floor(it.percent(Position(s.chapter, c.canonicalStart(s.page))))) + "  ·  " } ?: ""
        drawPage(bmp, c, s.page, f, look.theme, (if (s.page == 0) book!!.title else c.content.title) ?: "", percent + "${s.page + 1} of ${c.pages.size}")
        val drew = ms(t)
        queueEvent {
            val u = System.nanoTime(); val id = IntArray(1); GLES30.glGenTextures(1, id, 0); GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, id[0])
            for ((k, v) in listOf(GLES30.GL_TEXTURE_MIN_FILTER to GLES30.GL_LINEAR, GLES30.GL_TEXTURE_MAG_FILTER to GLES30.GL_LINEAR, GLES30.GL_TEXTURE_WRAP_S to GLES30.GL_CLAMP_TO_EDGE, GLES30.GL_TEXTURE_WRAP_T to GLES30.GL_CLAMP_TO_EDGE)) GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, k, v)
            GLUtils.texImage2D(GLES30.GL_TEXTURE_2D, 0, bmp, 0); bmp.recycle(); textures[key] = id[0]
            Log.i(TAG, "picture of $s: drawn ${"%.1f".format(drew)} ms, handed to the graphics chip ${"%.1f".format(ms(u))} ms")
        }
    }

    // MARK: turning

    private var velocity: VelocityTracker? = null
    private var downX = 0f; private var downY = 0f; private var dragging = false
    private fun pt(v: Float) = v / density
    private val w get() = width / density
    private val h get() = height / density

    private fun begin(forward: Boolean, kind: String): Turn? {
        if (turn != null || nearTo != spot) return null
        val other = (if (forward) near.second else near.first) ?: return null
        return Turn(if (forward) spot else other, if (forward) other else spot, forward, kind)
    }

    fun tap(forward: Boolean) {
        if (turn == null && nearTo != null && nearTo != spot) { main.postDelayed({ tap(forward) }, 8); return } // the last turn just landed; its neighbors are on their way
        val t = begin(forward, "tap") ?: return
        t.grabY = h * 0.82f; t.x = if (forward) w else -w; t.y = t.grabY; t.arc = h * 0.05f
        animate(t, if (forward) -w else w, 0.34f, -1f, forward); turn = t; renderMode = RENDERMODE_CONTINUOUSLY
    }
    private fun animate(t: Turn, toX: Float, duration: Float, speed: Float, over: Boolean) { t.fromX = t.x; t.fromY = t.y; t.toX = toX; t.toY = t.grabY; t.duration = duration; t.speed = speed; t.over = over; t.begun = 0L; t.moving = true }

    override fun onTouchEvent(e: MotionEvent): Boolean {
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN -> { downX = pt(e.x); downY = pt(e.y); dragging = false; velocity = VelocityTracker.obtain().also { it.addMovement(e) } }
            MotionEvent.ACTION_MOVE -> {
                velocity?.addMovement(e); val x = pt(e.x); val y = pt(e.y)
                if (!dragging && abs(x - downX) > 8 && abs(x - downX) > abs(y - downY)) {
                    begin(x < downX, "drag")?.let { t -> dragging = true; t.grabY = downY.coerceIn(0f, h); t.downX = downX; t.downY = downY; drag(t, x, y); turn = t; renderMode = RENDERMODE_CONTINUOUSLY }
                } else if (dragging) turn?.let { drag(it, x, y) }
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                val v = velocity?.let { it.addMovement(e); it.computeCurrentVelocity(1000); pt(it.xVelocity) } ?: 0f; velocity?.recycle(); velocity = null
                val t = turn
                if (dragging && t != null) {
                    val over = Curl.turnsOver(t.x, v, w); val to = if (over) -w else w
                    val speed = max(0f, (if (over) -v else v) * Curl.dragGain(t.downX, w, w * 0.1f, !t.forward)); val distance = abs(to - t.x); val d = Curl.releaseDuration(distance, speed)
                    animate(t, to, d, if (distance > 0) speed * d / distance else 0f, over)
                } else if (!dragging && e.actionMasked == MotionEvent.ACTION_UP) { if (downX > w * 0.66f) tap(true) else if (downX < w * 0.33f) tap(false) else performClick() }
                dragging = false
            }
        }
        return true
    }
    private fun drag(t: Turn, x: Float, y: Float) { t.y = t.grabY + y - t.downY; t.x = Curl.draggedEdgeX(t.downX, x, w, w * 0.1f, !t.forward) }

    /** Holds a turn part-way, for a picture. */
    fun freeze(fingerX: Float, fingerY: Float) { frozen = Curl.state(w * fingerX, h * fingerY, h * 0.82f, w, h); requestRender() }
    fun unfreeze() { frozen = null; requestRender() }
    val ready get() = near.second != null && progress != null

    private fun landed(t: Turn, now: Long) {
        val moved = t.forward == t.over
        if (moved) spot = if (t.forward) t.under else t.front
        turn = null; renderMode = RENDERMODE_WHEN_DIRTY
        val gaps = t.times.zipWithNext { a, b -> (b - a) / 1e6 }
        Log.i(TAG, "turn ${t.kind} ${if (t.forward) "forward" else "back"}: first frame ${"%.1f".format((t.first - t.asked) / 1e6)} ms, ${t.times.size} frames in ${"%.0f".format((now - t.first) / 1e6)} ms, usual gap ${"%.1f".format(gaps.sorted().getOrElse(gaps.size / 2) { 0.0 })} ms, worst ${"%.1f".format(gaps.maxOrNull() ?: 0.0)} ms, our own work ${"%.2f".format(t.drawNs / 1e6 / max(1, t.times.size))} ms a frame")
        requestRender(); if (moved) work.execute { report(); neighbors() }
    }

    // MARK: OpenGL

    private var sheet = 0; private var quad = 0; private var grid = 0; private var indices = 0; private var count = 0
    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        Log.i(TAG, "graphics: ${GLES30.glGetString(GLES30.GL_RENDERER)}")
        sheet = program(SHEET_VERTEX, SHARED + SHEET_FRAGMENT); quad = program(QUAD_VERTEX, SHARED + QUAD_FRAGMENT)
        val cols = 56; val rows = 72; val g = FloatArray((cols + 1) * (rows + 1) * 2); var i = 0
        for (r in 0..rows) for (c in 0..cols) { g[i++] = c / cols.toFloat(); g[i++] = r / rows.toFloat() }
        val ix = ShortArray(cols * rows * 6); i = 0
        for (r in 0 until rows) for (c in 0 until cols) { val a = r * (cols + 1) + c; val d = a + cols + 1; for (v in intArrayOf(a, d, a + 1, a + 1, d, d + 1)) ix[i++] = v.toShort() }
        count = ix.size; val b = IntArray(2); GLES30.glGenBuffers(2, b, 0); grid = b[0]; indices = b[1]
        GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER, grid); GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER, g.size * 4, ByteBuffer.allocateDirect(g.size * 4).order(ByteOrder.nativeOrder()).asFloatBuffer().put(g).apply { position(0) }, GLES30.GL_STATIC_DRAW)
        GLES30.glBindBuffer(GLES30.GL_ELEMENT_ARRAY_BUFFER, indices); GLES30.glBufferData(GLES30.GL_ELEMENT_ARRAY_BUFFER, ix.size * 2, ByteBuffer.allocateDirect(ix.size * 2).order(ByteOrder.nativeOrder()).asShortBuffer().put(ix).apply { position(0) }, GLES30.GL_STATIC_DRAW)
        GLES30.glEnableVertexAttribArray(0); GLES30.glVertexAttribPointer(0, 2, GLES30.GL_FLOAT, false, 0, 0)
        GLES30.glEnable(GLES30.GL_DEPTH_TEST); GLES30.glDepthFunc(GLES30.GL_LEQUAL)
        if (textures.isNotEmpty()) { textures.clear(); work.execute { made.clear(); refresh() } }
    }
    override fun onSurfaceChanged(gl: GL10?, w: Int, h: Int) = GLES30.glViewport(0, 0, w, h)

    private var shown = false
    private fun picture(s: Spot) = (textures[s to version] ?: textures.entries.lastOrNull { it.key.first == s }?.value).also { if (it != null) shown = true else if (shown) Log.w(TAG, "NO PICTURE of $s") }
    override fun onDrawFrame(gl: GL10?) {
        val now = System.nanoTime(); val bg = look.theme.background
        GLES30.glClearColor(bg.r.toFloat(), bg.g.toFloat(), bg.b.toFloat(), 1f); GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT or GLES30.GL_DEPTH_BUFFER_BIT)
        val t = turn; val f = frozen
        if (f != null) { near.second?.let { n -> page(picture(n), f, true); bend(picture(spot), f) }; return }
        if (t == null) { page(picture(spot), CurlState(1e6f, 0f, 1f, 0f, 0.5f), false); return }
        if (t.moving && t.begun == 0L) t.begun = now
        if (t.first == 0L) t.first = now
        t.times.add(now); var done = false
        if (t.moving) {
            val p = ((now - t.begun) / 1e9f / t.duration).coerceIn(0f, 1f); val e = if (t.speed < 0) Curl.tapProgress(p) else Curl.releaseProgress(p, t.speed)
            t.x = t.fromX + (t.toX - t.fromX) * e; t.y = t.fromY + (t.toY - t.fromY) * e - t.arc * sin(PI.toFloat() * e); done = p >= 1f
        }
        val s = Curl.state(t.x, t.y, t.grabY, w, h)
        page(picture(t.under), s, true); bend(picture(t.front), s); t.drawNs += System.nanoTime() - now
        if (done) landed(t, now)
    }

    private fun uniforms(p: Int, s: CurlState) {
        val th = look.theme; val dark = th.dark; val b = th.background
        fun u(n: String) = GLES30.glGetUniformLocation(p, n)
        GLES30.glUniform4f(u("background"), b.r.toFloat(), b.g.toFloat(), b.b.toFloat(), 1f); GLES30.glUniform4f(u("sheen"), 1f, 1f, 1f, if (dark) 0f else 0.16f)
        GLES30.glUniform2f(u("size"), w, h); GLES30.glUniform2f(u("axis"), s.ax, s.ay); GLES30.glUniform2f(u("n"), s.nx, s.ny); GLES30.glUniform1f(u("radius"), s.radius)
        GLES30.glUniform1f(u("seeThrough"), if (dark) 0.16f else 0.12f); GLES30.glUniform1f(u("shade"), if (dark) 0.5f else 0.35f); GLES30.glUniform1f(u("backLift"), if (dark) 0.08f else 0f)
        GLES30.glUniform1f(u("shadow"), if (dark) 0.6f else 0.3f); GLES30.glUniform1f(u("shadowWidth"), max(16f, w * 0.08f))
    }
    private fun page(tex: Int?, s: CurlState, shadowed: Boolean) {
        if (tex == null) return
        GLES30.glUseProgram(quad); uniforms(quad, s); GLES30.glUniform1f(GLES30.glGetUniformLocation(quad, "shadowed"), if (shadowed) 1f else 0f)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, tex); GLES30.glDrawArrays(GLES30.GL_TRIANGLE_STRIP, 0, 4)
    }
    private fun bend(tex: Int?, s: CurlState) {
        if (tex == null) return
        GLES30.glUseProgram(sheet); uniforms(sheet, s); GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, tex); GLES30.glDrawElements(GLES30.GL_TRIANGLES, count, GLES30.GL_UNSIGNED_SHORT, 0)
    }
    private fun program(v: String, f: String): Int {
        val p = GLES30.glCreateProgram()
        for ((type, src) in listOf(GLES30.GL_VERTEX_SHADER to v, GLES30.GL_FRAGMENT_SHADER to f)) {
            val s = GLES30.glCreateShader(type); GLES30.glShaderSource(s, src); GLES30.glCompileShader(s); val ok = IntArray(1); GLES30.glGetShaderiv(s, GLES30.GL_COMPILE_STATUS, ok, 0)
            check(ok[0] == 1) { GLES30.glGetShaderInfoLog(s) }; GLES30.glAttachShader(p, s)
        }
        GLES30.glLinkProgram(p); return p
    }
    companion object { const val TAG = "trial" }
}

private const val UNIFORMS = """
uniform vec4 background; uniform vec4 sheen; uniform vec2 size; uniform vec2 axis; uniform vec2 n; uniform float radius;
uniform float seeThrough; uniform float shade; uniform float backLift; uniform float shadow; uniform float shadowWidth; uniform float shadowed;
const float PI = 3.14159265;
"""
private const val CLIP = "vec4 clip(vec2 p, float d) { return vec4(p.x / size.x * 2.0 - 1.0, 1.0 - p.y / size.y * 2.0, d * 2.0 - 1.0, 1.0); }\n"
/** PageCurl.metal, line for line, for one page on its own. */
private const val SHARED = """#version 300 es
precision highp float;
$UNIFORMS
float flapShadow(vec2 p, float s) {
    float r = max(radius, 0.001);
    vec2 above = p + n * (PI * r - 2.0 * s);
    vec2 off = max(vec2(0.0), max(-above, above - size));
    float farthest = max(max(dot(-axis, n), dot(vec2(size.x, 0.0) - axis, n)), max(dot(vec2(0.0, size.y) - axis, n), dot(size - axis, n)));
    float turned = max(farthest - PI * r, 0.0);
    float reach = min(shadowWidth * 0.7, 2.0 + 0.4 * turned);
    return 0.8 * shadow * exp(-length(off) / reach) * smoothstep(0.0, 40.0, turned) * clamp(radius / 12.0, 0.0, 1.0);
}
"""
private const val SHEET_VERTEX = """#version 300 es
precision highp float;
$UNIFORMS $CLIP
layout(location = 0) in vec2 grid; out vec2 uv; out vec3 normal;
void main() {
    vec2 p = grid * size; float r = max(radius, 0.001); float s = dot(p - axis, n); vec3 at; float lift = 0.0;
    if (s <= 0.0) { at = vec3(p, 0.0); normal = vec3(0.0, 0.0, 1.0); }
    else if (s < PI * r) { float a = s / r; at = vec3(p - s * n + n * (r * sin(a)), r * (1.0 - cos(a))); normal = vec3(-n * sin(a), cos(a)); }
    else { at = vec3(p - s * n - n * (s - PI * r), 2.0 * r); normal = vec3(0.0, 0.0, -1.0); lift = 0.5; }
    gl_Position = clip(at.xy, clamp(0.5 - (at.z + lift) * 0.001, 0.05, 0.5)); uv = grid;
}
"""
private const val SHEET_FRAGMENT = """
in vec2 uv; in vec3 normal; out vec4 color; uniform sampler2D front;
void main() {
    bool isFront = normal.z >= 0.0; vec3 m = normalize(normal); if (!isFront) m = -m;
    vec4 print = texture(front, uv);
    vec3 c = isFront ? print.rgb : mix(background, print, seeThrough).rgb + backLift * clamp(radius / 12.0, 0.0, 1.0);
    vec3 light = normalize(vec3(-0.35, -0.45, 1.0));
    c *= mix(1.0, clamp(max(dot(m, light), 0.0) / light.z, 0.0, 1.0), shade);
    vec2 p = uv * size; float s = dot(p - axis, n);
    if (isFront && s <= 0.0) c *= 1.0 - flapShadow(p, s);
    c += sheen.rgb * sheen.a * max(dot(m, light), 0.0) * sin(PI * clamp(1.0 - m.z, 0.0, 1.0));
    color = vec4(clamp(c, 0.0, 1.0), 1.0);
}
"""
private const val QUAD_VERTEX = """#version 300 es
precision highp float;
$UNIFORMS $CLIP
out vec2 uv;
void main() { uv = vec2(float(gl_VertexID & 1), float(gl_VertexID >> 1)); gl_Position = clip(uv * size, 0.9); }
"""
private const val QUAD_FRAGMENT = """
in vec2 uv; out vec4 color; uniform sampler2D page;
void main() {
    vec3 c = texture(page, uv).rgb;
    if (shadowed > 0.5) {
        vec2 p = uv * size; float past = dot(p - axis, n); float s = past - radius;
        if (s > 0.0) c *= 1.0 - shadow * exp(-s / max(shadowWidth, 1.0)) * clamp(radius / 12.0, 0.0, 1.0);
        else if (past <= 0.0) c *= 1.0 - flapShadow(p, past);
    }
    color = vec4(c, 1.0);
}
"""
