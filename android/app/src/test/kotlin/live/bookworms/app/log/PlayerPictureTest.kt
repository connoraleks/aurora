package live.bookworms.app.log

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.net.Uri
import android.os.Looper
import android.webkit.WebResourceRequest
import android.webkit.WebView
import java.io.File
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf

/** The reader's page doesn't run here: it does in the phone tests, and here it says what the test has it say. */
@RunWith(RobolectricTestRunner::class)
class PlayerPictureTest {
    private val context: Context = RuntimeEnvironment.getApplication()
    private val scope = CoroutineScope(Dispatchers.Default)
    private var web: WebView? = null

    @After fun stop() = scope.cancel()

    private fun until(what: String, done: () -> Boolean) {
        val end = System.nanoTime() + 5_000_000_000
        while (!done()) {
            check(System.nanoTime() < end) { "never $what" }
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(5)
        }
    }

    private fun picture(width: Int, height: Int, color: Int) = File(context.cacheDir, "picture.png").also { file ->
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).apply { eraseColor(color) }
        file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }.let(Uri::fromFile)

    private fun reads(picture: Uri, most: Duration = 1.minutes, page: (Context) -> WebView = { WebView(it).also { made -> web = made } }): Deferred<PictureText> =
        scope.async { PlayerPictureReader(context, most, page).read(picture) }

    private fun opened() = until("opened the page") { web?.let { shadowOf(it).lastLoadedUrl } != null }
    private fun phone() = shadowOf(web).getJavascriptInterface("phone") as PlayerPictureReader.Answers
    private fun asks(url: String) = shadowOf(web).webViewClient.shouldInterceptRequest(web, object : WebResourceRequest {
        override fun getUrl() = Uri.parse(url)
        override fun isForMainFrame() = false
        override fun isRedirect() = false
        override fun hasGesture() = false
        override fun getMethod() = "GET"
        override fun getRequestHeaders() = emptyMap<String, String>()
    })!!

    private fun Deferred<PictureText>.came(): PictureText {
        until("answered") { isCompleted }
        @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
        return getCompleted()
    }

    @Test fun `the page gets the picture cleared up, and its words come back in rows`() {
        val answer = reads(picture(40, 20, Color.rgb(16, 20, 24)))
        opened()
        assertEquals("$PAGE/index.html", shadowOf(web).lastLoadedUrl)
        val given = asks("$PAGE/picture.png").data.use(BitmapFactory::decodeStream)
        assertEquals(listOf(40, 20), listOf(given.width, given.height))
        assertEquals("Dark becomes light", Color.WHITE, given.getPixel(5, 5))
        phone().read("""[[{"text":"leaves","x0":0,"x1":70,"height":20},{"text":"Chapter","x0":111.5,"x1":180,"height":14},{"text":"XVI","x0":190,"x1":210,"height":14}],[{"text":"8h left","x0":0,"x1":0,"height":0}]]""")
        assertEquals(PictureText.Words("leaves\tChapter XVI\n8h left"), answer.came())
        assertTrue("The page is gone", shadowOf(web).wasDestroyCalled())
    }

    @Test fun `a large picture is made smaller, as on the website`() {
        reads(picture(1500, 3000, Color.WHITE))
        opened()
        val given = asks("$PAGE/picture.png").data.use(BitmapFactory::decodeStream)
        assertEquals(listOf(1000, 2000), listOf(given.width, given.height))
    }

    @Test fun `the page has its own files and nothing else`() {
        reads(picture(4, 4, Color.WHITE))
        opened()
        for (name in listOf("index.html", "reader.js", "tesseract.min.js", "worker.min.js", "tesseract-core-simd-lstm.js", "tesseract-core-simd-lstm.wasm", "eng.traineddata")) {
            val file = asks("$PAGE/$name")
            assertEquals(name, 200, file.statusCode)
            assertTrue(name, file.data.use { it.read() } >= 0)
        }
        for (url in listOf("$PAGE/", "$PAGE/fonts.txt", "$PAGE/../index.html", "https://example.com/index.html", "http://appassets.androidplatform.net/index.html", "file:///android_asset/reader/index.html")) {
            val file = asks(url)
            assertEquals(url, 404, file.statusCode)
            assertEquals(url, -1, file.data.read())
        }
        with(web!!.settings) {
            assertTrue(blockNetworkLoads)
            assertFalse(allowFileAccess)
            assertFalse(allowContentAccess)
        }
    }

    @Test fun `what isn't a picture couldn't be opened`() {
        assertEquals(PictureText.Unopened, reads(Uri.fromFile(File(context.cacheDir, "gone.png"))).came())
        val words = File(context.cacheDir, "words.png").apply { writeText("not a picture") }
        assertEquals(PictureText.Unopened, reads(Uri.fromFile(words)).came())
        assertNull("No page was opened for it", web)
    }

    @Test fun `a reader that fails, breaks off or talks nonsense couldn't read it`() {
        for (goesWrong in listOf<() -> Unit>({ phone().failed() }, { phone().read("nonsense") }, { assertTrue(shadowOf(web).webViewClient.onRenderProcessGone(web, null)) })) {
            web = null
            val answer = reads(picture(4, 4, Color.WHITE))
            opened()
            goesWrong()
            assertEquals(PictureText.Unread, answer.came())
            assertTrue(shadowOf(web).wasDestroyCalled())
        }
    }

    @Test fun `a phone without a WebView couldn't read it`() =
        assertEquals(PictureText.Unread, reads(picture(4, 4, Color.WHITE)) { throw android.util.AndroidRuntimeException("No WebView installed") }.came())

    @Test fun `it gives up when it takes too long`() {
        val answer = reads(picture(4, 4, Color.WHITE), most = 300.milliseconds)
        assertEquals(PictureText.Unread, answer.came())
        web?.let { assertTrue(shadowOf(it).wasDestroyCalled()) }
    }

    @Test fun `stopping it closes the page`() {
        val answer = reads(picture(4, 4, Color.WHITE))
        opened()
        answer.cancel()
        until("closed the page") { shadowOf(web).wasDestroyCalled() }
    }

    private companion object {
        const val PAGE = "https://appassets.androidplatform.net"
    }
}
