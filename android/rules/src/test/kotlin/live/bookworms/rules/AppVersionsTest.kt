package live.bookworms.rules

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AppVersionsTest {
    @Test fun `compares versions as the website does`() = replay<List<String>, Int>("version-compare") { (a, b) -> AppVersions.compare(a, b).coerceIn(-1, 1) }

    private fun latest(version: String?, oldest: String? = "0.1") = AppVersions.Latest(version, oldest, "https://play.example/app")

    @Test fun `tells of a newer version only`() {
        assertEquals("1.1", AppVersions.newer(latest("1.1"), "1.0"))
        assertNull(AppVersions.newer(latest("1.1"), "1.1"))
        assertNull(AppVersions.newer(latest("1.1"), "1.2"))
    }

    @Test fun `says nothing while there is no release, and nothing to a build from a computer`() {
        assertNull(AppVersions.newer(latest(null), "1.0"))
        assertNull(AppVersions.newer(latest("1.1"), null))
        assertFalse(AppVersions.tooOld(latest("1.1", oldest = "1.1"), null))
    }

    @Test fun `is too old only when there is something newer to get`() {
        assertTrue(AppVersions.tooOld(latest("1.2", oldest = "1.1"), "1.0"))
        assertFalse(AppVersions.tooOld(latest("1.2", oldest = "1.1"), "1.1"))
        assertFalse(AppVersions.tooOld(latest(null, oldest = "1.1"), "1.0"))
        assertFalse(AppVersions.tooOld(latest("1.2", oldest = null), "1.0"))
    }
}
