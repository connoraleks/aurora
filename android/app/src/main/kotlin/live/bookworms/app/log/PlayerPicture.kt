package live.bookworms.app.log

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import kotlin.math.max
import kotlin.math.roundToInt
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.runInterruptible
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import live.bookworms.app.R
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.rules.PlayerPicture
import live.bookworms.rules.PlayerText
import live.bookworms.rules.PlayerWord

/** What came of reading a picture. */
sealed interface PictureText {
    /** One row to a line, with a tab between things that stand apart. */
    data class Words(val text: String) : PictureText
    data object Unopened : PictureText
    data object Unread : PictureText
}

fun interface PictureReader {
    suspend fun read(picture: Uri): PictureText
}

/** Another reader, for a test. */
val LocalPictureReader = staticCompositionLocalOf<PictureReader?> { null }

/** The picture being read. It lives with the page under the sheet, so it goes on while the phone turns. */
class PictureModel : ViewModel() {
    var reading by mutableStateOf(false)
        private set
    var found by mutableStateOf<PictureText?>(null)
        private set
    private var job: Job? = null

    fun read(reader: PictureReader, picture: Uri) {
        stop()
        reading = true
        job = viewModelScope.launch {
            found = reader.read(picture)
            reading = false
        }
    }

    /** What was [found] is on the sheet. */
    fun taken() {
        found = null
    }

    fun stop() {
        job?.cancel()
        reading = false
        found = null
    }
}

/** Fills in your place from a screenshot of the Audible player, which never leaves the phone. */
@Composable
fun PicturePart(form: LogForm, model: PictureModel) {
    val context = LocalContext.current.applicationContext
    val reader = LocalPictureReader.current ?: remember(context) { PlayerPictureReader(context) }
    val photos = rememberLauncherForActivityResult(PickVisualMedia()) { picture -> if (picture != null) model.read(reader, picture) }
    LaunchedEffect(model.found) {
        model.found?.let(form::fill)
        model.taken()
    }
    FormPart("A screenshot of the Audible player. It's read on your phone, not uploaded.") {
        PillButton(
            if (model.reading) "Reading screenshot…" else "Fill in from a screenshot", { photos.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly)) },
            Modifier.fillMaxWidth(), PillKind.Secondary, enabled = !model.reading,
            icon = {
                if (model.reading) CircularProgressIndicator(Modifier.size(20.dp), color = Theme.colors.ink, strokeWidth = 2.5.dp) else TextIcon(R.drawable.scan, 20.dp, Theme.colors.ink)
            },
        )
        form.pictureNote?.let { Text(it, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted, style = Theme.callout) }
    }
}

/**
 * The website's own reader (tesseract.js), in a page nobody sees. The page has the app's files and
 * the picture, and no way to anything else: no network, no files, nothing kept. So both read alike,
 * and nothing leaves the phone. [most] is how long it may take.
 */
class PlayerPictureReader(private val context: Context, private val most: Duration = 30.seconds, private val page: (Context) -> WebView = ::WebView) : PictureReader {
    override suspend fun read(picture: Uri): PictureText = withTimeoutOrNull(most) {
        val png = runInterruptible(Dispatchers.IO) { cleared(picture) } ?: return@withTimeoutOrNull PictureText.Unopened
        words(png)?.let(PictureText::Words)
    } ?: PictureText.Unread

    /** The picture as the reader likes it, as a PNG. Null when it can't be opened. */
    private fun cleared(picture: Uri): ByteArray? {
        val bitmap = try {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, picture)) { decoder, info, _ ->
                // To get at its dots.
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                decoder.isMutableRequired = true
                val scale = LARGEST / max(info.size.width, info.size.height)
                if (scale < 1) decoder.setTargetSize((info.size.width * scale).roundToInt().coerceAtLeast(1), (info.size.height * scale).roundToInt().coerceAtLeast(1))
            }
        } catch (_: IOException) {
            return null
        } catch (_: SecurityException) {
            return null
        }
        val pixels = IntArray(bitmap.width * bitmap.height)
        bitmap.getPixels(pixels, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
        PlayerPicture.clear(pixels)
        bitmap.setPixels(pixels, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
        return ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
    }

    private suspend fun words(png: ByteArray): String? = withContext(Dispatchers.Main) {
        val web = try {
            page(context)
        } catch (_: RuntimeException) {
            // No WebView on this phone, or it is just being updated.
            return@withContext null
        }
        val answers = Answers()
        try {
            open(web, png, answers)
            answers.rows.await()?.let(::text)
        } finally {
            web.destroy()
        }
    }

    // Only this app's own page is ever in it.
    @SuppressLint("SetJavaScriptEnabled", "JavascriptInterface")
    private fun open(web: WebView, png: ByteArray, answers: Answers) {
        with(web.settings) {
            javaScriptEnabled = true
            blockNetworkLoads = true
            allowFileAccess = false
            allowContentAccess = false
            cacheMode = WebSettings.LOAD_NO_CACHE
        }
        web.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest) = file(request.url.toString(), png)
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) = true

            /** Its process ran out of room. Left alone that would close the app. */
            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail?): Boolean {
                answers.failed()
                return true
            }
        }
        web.addJavascriptInterface(answers, "phone")
        web.loadUrl("$PAGE/index.html")
    }

    /** A file of the page. What isn't one doesn't exist, wherever it is. */
    private fun file(url: String, png: ByteArray): WebResourceResponse {
        val name = url.removePrefix("$PAGE/")
        val type = FILES[name]?.takeIf { name != url } ?: return WebResourceResponse("text/plain", "utf-8", 404, "Not found", emptyMap(), ByteArrayInputStream(ByteArray(0)))
        return WebResourceResponse(
            type, if (type.startsWith("text/")) "utf-8" else null, 200, "OK", emptyMap(),
            if (name == PICTURE) ByteArrayInputStream(png) else context.assets.open("reader/$name"),
        )
    }

    /** What the page says, from a thread of its own. */
    class Answers {
        internal val rows = CompletableDeferred<String?>()

        @JavascriptInterface
        fun read(found: String) {
            rows.complete(found)
        }

        @JavascriptInterface
        fun failed() {
            rows.complete(null)
        }
    }

    @Serializable
    private data class Word(val text: String, val x0: Double, val x1: Double, val height: Double)

    private fun text(rows: String): String? = try {
        Json.decodeFromString<List<List<Word>>>(rows).joinToString("\n") { row -> PlayerText.rowText(row.map { PlayerWord(it.text, it.x0, it.x1, it.height) }) }
    } catch (_: SerializationException) {
        null
    }

    private companion object {
        /** The longer side, as on the website: more makes it slower and no better. */
        const val LARGEST = 2000.0

        /** An address Android keeps for pages out of an app, so it is nobody's. */
        const val PAGE = "https://appassets.androidplatform.net"
        const val PICTURE = "picture.png"

        /** assets/reader, and what build.gradle.kts adds to it. */
        val FILES = mapOf(
            "index.html" to "text/html", "reader.js" to "text/javascript", PICTURE to "image/png",
            "tesseract.min.js" to "text/javascript", "worker.min.js" to "text/javascript",
            "tesseract-core-simd-lstm.js" to "text/javascript", "tesseract-core-simd-lstm.wasm" to "application/wasm",
            "eng.traineddata" to "application/octet-stream",
        )
    }
}
