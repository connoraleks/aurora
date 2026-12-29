package live.bookworms.app.design

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.unit.dp
import coil3.ImageLoader
import coil3.SingletonImageLoader
import coil3.annotation.DelicateCoilApi
import coil3.asImage
import coil3.test.FakeImageLoaderEngine
import live.bookworms.rules.PageTheme
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

/** The same page in three looks: headings, text, a card, a field, buttons, progress and covers. */
@OptIn(DelicateCoilApi::class)
@RunWith(RobolectricTestRunner::class)
class ThemePictures {
    private fun cover(top: Int, bottom: Int) = Bitmap.createBitmap(200, 300, Bitmap.Config.ARGB_8888).apply {
        Canvas(this).drawRect(0f, 0f, 200f, 300f, Paint().apply { shader = LinearGradient(0f, 0f, 0f, 300f, top, bottom, Shader.TileMode.CLAMP) })
    }

    private val covers = listOf(
        cover(0xFF2F6F62.toInt(), 0xFFE3B34C.toInt()), cover(0xFFB03A2E.toInt(), 0xFF2B1B17.toInt()),
        cover(0xFF3B5BA5.toInt(), 0xFFE87A5D.toInt()), cover(0xFFF3B941.toInt(), 0xFF3B5BA5.toInt()),
    )

    @Before fun answers() {
        val engine = FakeImageLoaderEngine.Builder().apply { covers.forEachIndexed { i, it -> intercept("https://covers.example/$i.jpg", it.asImage()) } }.build()
        SingletonImageLoader.setUnsafe(ImageLoader.Builder(RuntimeEnvironment.getApplication()).components { add(engine) }.build())
    }

    @After fun reset() = SingletonImageLoader.reset()

    @Test fun `the app's own look`() = picture("theme-own") { Sample() }

    @Test fun `rainy window`() = picture("theme-rain", theme = PageTheme(backdrop = "rain", accent = "sky", font = "rounded"), covers = covers) { Sample() }

    @Test fun `a gray of your own`() = picture("theme-gray", theme = PageTheme(backdrop = "custom", backdropColor = "#808080"), glow = true, covers = covers) { Sample() }

    @Composable
    private fun Sample() = Box(Modifier.page()) {
        Column(Modifier.padding(20.dp).widthIn(max = 560.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text("Good evening, Sam", style = Theme.display(30))
            Text("Two books on the go, and a third waiting.", color = Theme.colors.inkMuted)
            Text("Straight on the page, quieter still", color = Theme.colors.inkFaint, style = Theme.footnote)
            GlassPanel(Modifier.fillMaxWidth()) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text("On a card", style = Theme.display(20))
                    Text("62% read, two hours left", color = Theme.colors.inkMuted)
                    Box(Modifier.fillMaxWidth().height(6.dp).background(Theme.colors.surfaceSunken, CircleShape)) {
                        Box(Modifier.fillMaxWidth(0.62f).height(6.dp).background(Brush.horizontalGradient(Theme.colors.aurora), CircleShape))
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        for ((at, title) in listOf("Piranesi", "Circe", "The Left Hand of Darkness").withIndex()) {
                            BookCover(title, "An Author", "https://covers.example/$at.jpg".takeIf { at != 2 }, Modifier.width(72.dp))
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        for (color in listOf(Theme.colors.accent, Theme.colors.accentSoft, Theme.colors.success, Theme.colors.warning, Theme.colors.danger, Theme.colors.focus)) {
                            Box(Modifier.size(20.dp).background(color, CircleShape))
                        }
                    }
                }
            }
            GlassField(TextFieldState(), "Email", Modifier.fillMaxWidth())
            PillButton("Keep reading", {}, Modifier.fillMaxWidth())
            PillButton("Not now", {}, Modifier.fillMaxWidth(), kind = PillKind.Secondary)
        }
    }
}
