package live.bookworms.rules

import java.time.Instant
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Test

/** What somebody put on their page, read as the website reads it. */
class ProfileSpaceTest {
    @Test fun `a page reads as on the website, whatever the database sends`() = replay<JsonElement, ProfileSpace>("page-space") { ProfileSpace.of(it) }

    @Test fun `the books it glows with`() = replay<JsonElement, List<String>>("page-glow") { raw -> ProfileSpace.of(raw).glow.map(SpaceBook::id) }

    @Serializable
    private data class Set(val setAt: String, val pinned: Boolean)

    @Test fun `how old a status is`() = replay<Set, String>("status-age") { (setAt, pinned) -> PageStatus("", setAt, pinned).age(Instant.parse("2026-12-31T12:00:00Z")).orEmpty() }

    @Test fun `nothing at all is a page nobody touched`() = assertEquals(ProfileSpace(), ProfileSpace.of(null))
}
