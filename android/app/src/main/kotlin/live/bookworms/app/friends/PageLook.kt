package live.bookworms.app.friends

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import live.bookworms.app.data.GlowBook
import live.bookworms.app.design.PageDress
import live.bookworms.app.design.Theme
import live.bookworms.app.design.dressOf
import live.bookworms.app.design.rememberGlow
import live.bookworms.rules.ProfileSpace

private const val GLOWING = 7

/**
 * Somebody's page in the theme they gave it, lit by their books (PageTheming on the iPhone). It's in
 * your look until theirs is known ([space]), and stays in it when the app wears this theme [already].
 * Whatever opens over the page belongs outside, in yours.
 */
@Composable
internal fun Worn(space: ProfileSpace?, already: Boolean = false, content: @Composable () -> Unit) {
    val own = space?.takeUnless { already }
    val glow = own?.let { rememberGlow(remember(it) { it.glow.take(GLOWING).map { book -> GlowBook(book.id, book.title, book.coverUrl) } }) }
    PageDress(own?.let { dressOf(Theme.look, it.theme) }, glow, content)
}
