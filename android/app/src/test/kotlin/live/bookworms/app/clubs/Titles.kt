package live.bookworms.app.clubs

import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.rules.HeldTitle
import live.bookworms.rules.Superlative
import live.bookworms.rules.Superlatives

val TITLES = Superlatives(on = true, members = 4, titles = listOf(HeldTitle(Superlative.Talker, 12, listOf("ana", ME)), HeldTitle(Superlative.PageTurner, 1_204, listOf("leo"))))

/** Tidewater hands out its titles: Ana and you talk most, and Leo turns the most pages. */
fun FakeBackend.withTitles(titles: Superlatives = TITLES) = apply {
    withClubs()
    superlatives = mapOf("tide" to titles)
}
