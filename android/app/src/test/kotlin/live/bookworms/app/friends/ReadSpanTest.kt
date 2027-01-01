package live.bookworms.app.friends

import org.junit.Assert.assertEquals
import org.junit.Test

/** The days a buddy read starts and finishes. */
class ReadSpanTest {
    private val january = ReadSpan("2027-01-01", "2027-01-28")

    @Test fun `it's four weeks at first`() = assertEquals(january, ReadSpan.from("2027-01-01"))

    @Test fun `a start within it leaves the end`() = assertEquals(ReadSpan("2027-01-28", "2027-01-28"), january.startingOn("2027-01-28"))

    @Test fun `a start past the end takes the end along`() = assertEquals(ReadSpan("2027-02-01", "2027-02-28"), january.startingOn("2027-02-01"))

    @Test fun `it never lasts longer than the database takes`() {
        assertEquals(ReadSpan("2025-06-01", "2026-06-02"), january.startingOn("2025-06-01"))
        assertEquals("2028-01-02", january.lastEnd)
    }

    @Test fun `an end before the start is the start`() {
        assertEquals(january.copy(ends = "2027-01-01"), january.endingOn("2026-12-01"))
        assertEquals(january.copy(ends = "2028-01-02"), january.endingOn("2029-01-01"))
    }
}
