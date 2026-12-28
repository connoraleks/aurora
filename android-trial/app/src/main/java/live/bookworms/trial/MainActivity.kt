package live.bookworms.trial

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.os.*
import android.util.TypedValue
import android.view.*
import android.widget.*
import live.bookworms.trial.engine.Position

/** Throwaway. Launch options for pictures: book, chapter, offset, theme, scale, curl (0 to 1), curlY, bars=false. */
class MainActivity : Activity() {
    private lateinit var reader: ReaderView
    private lateinit var bars: LinearLayout
    private lateinit var place: TextView
    private val main = Handler(Looper.getMainLooper())

    override fun onCreate(state: Bundle?) { super.onCreate(state); show(intent) }
    override fun onNewIntent(i: Intent) { super.onNewIntent(i); setIntent(i); show(i) }
    override fun onPause() { super.onPause(); reader.onPause() }
    override fun onResume() { super.onResume(); reader.onResume() }

    private fun show(i: Intent) {
        val name = i.getStringExtra("book") ?: "moby-dick"
        val theme = Theme.valueOf((i.getStringExtra("theme") ?: "paper").uppercase())
        reader = ReaderView(this, name) { r ->
            r.look.theme = theme
            if (i.hasExtra("scale")) r.setTextScale(i.getFloatExtra("scale", 1f))
            r.go(Position(i.getIntExtra("chapter", if (name == "alice") 0 else 7), i.getIntExtra("offset", 0)))
            if (i.hasExtra("check")) r.check(i.getIntExtra("check", 50) * 1000L)
            if (i.hasExtra("curl")) { fun tryIt() { if (r.ready) r.freeze(i.getFloatExtra("curl", 0f), i.getFloatExtra("curlY", 0.75f)) else main.postDelayed({ tryIt() }, 200) }; tryIt() }
        }
        val root = FrameLayout(this); root.addView(reader)
        place = TextView(this).apply { textSize = 11f; setTextColor(Color.WHITE); setPadding(24, 12, 24, 12) }
        reader.onMoved = { place.text = "Place saved for both phones: $it" }
        bars = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(0xE6202020.toInt()); fitsSystemWindows = true; visibility = if (i.getBooleanExtra("bars", false)) View.VISIBLE else View.GONE; addView(place) }
        val row = LinearLayout(this); bars.addView(HorizontalScrollView(this).apply { addView(row) })
        fun button(t: String, act: () -> Unit) = row.addView(Button(this).apply { text = t; isAllCaps = false; setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f); setOnClickListener { act() } })
        button("A−") { reader.setTextScale((reader.textScale - 0.15f).coerceAtLeast(0.7f)) }; button("A+") { reader.setTextScale((reader.textScale + 0.15f).coerceAtMost(2.5f)) }
        for (t in Theme.entries) button(t.name.lowercase().replaceFirstChar { it.uppercase() }) { reader.setTheme(t) }
        button("Other book") { startActivity(Intent(this, MainActivity::class.java).putExtra("book", if (name == "alice") "moby-dick" else "alice")) }
        button("Audible check") { startActivity(Intent(this, SoundActivity::class.java)) }
        root.addView(bars, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM))
        reader.setOnClickListener { bars.visibility = if (bars.visibility == View.GONE) View.VISIBLE else View.GONE }
        setContentView(root)
        window.insetsController?.let { it.hide(WindowInsets.Type.systemBars()); it.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE }
    }
}
