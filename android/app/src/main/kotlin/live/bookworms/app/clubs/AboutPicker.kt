package live.bookworms.app.clubs

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import live.bookworms.app.R
import live.bookworms.app.design.PickList
import live.bookworms.app.design.SmallPill
import live.bookworms.rules.About

/** Says what a new comment is about, and changes it. A book can have more chapters than a menu holds well. */
@Composable
internal fun AboutPicker(choices: List<About>, picked: About, pick: (About) -> Unit) {
    var open by rememberSaveable { mutableStateOf(false) }
    SmallPill(picked.label, { open = true }, after = R.drawable.down, says = "About ${picked.label}. Change what your comment is about")
    if (open) PickList("About", choices.map { it.label }, choices.indexOf(picked).takeIf { it >= 0 }, { open = false }) { pick(choices[it]) }
}
