package live.bookworms.app.stats

import androidx.compose.runtime.Composable
import live.bookworms.app.shell.SubPage

/** All your numbers (StatsView on the iPhone). */
@Composable
fun StatsPage(back: () -> Unit) = SubPage(back, "Reading stats") {}
