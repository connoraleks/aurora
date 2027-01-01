package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.junit.Test

/** What a club's library says about its books. */
class ClubLibraryTest {
    @Serializable
    private data class Editions(val ebook: Boolean, val audiobook: Boolean) { val it get() = ClubLibrary.Editions(ebook, audiobook) }

    @Serializable
    private data class EditionWords(val text: String, val open: String)

    @Test fun `names a free book's editions like the website`() = replay<Editions, EditionWords>("club-library-editions") { EditionWords(it.it.text, it.it.openText) }

    @Serializable
    private data class Copy(@SerialName("user_id") val who: String, @SerialName("book_id") val book: String, val status: String, @SerialName("progress_percent") val percent: Double, val rating: Int?) { val it get() = ClubLibrary.Copy(who, book, status, percent, rating) }

    @Serializable
    private data class Words(val number: String?, val title: String, val stars: Int?, val percent: Double?, val text: String?, val end: String?)

    private fun ShelfLabel.told() = Words(number, title, (second as? SecondLine.Stars)?.rating, (second as? SecondLine.Progress)?.percent, (second as? SecondLine.Text)?.text, end)

    @Test fun `labels the club's book like the website`() = replay<Copy?, Words>("club-library-read") { ClubLibrary.clubReadLabel("Dune", it?.it).told() }

    @Serializable
    private data class Free(val mine: Copy?, val readers: List<String>, val ebook: Boolean, val audiobook: Boolean)

    @Test fun `labels a free book like the website`() = replay<Free, Words>("club-library-free") { ClubLibrary.freeBookLabel("Emma", it.mine?.it, it.readers, ClubLibrary.Editions(it.ebook, it.audiobook)).told() }

    @Serializable
    private data class Place(val who: String, val place: String)

    @Test fun `says who is where like the website`() = replay<List<Copy>, List<Place>>("club-library-places") { all -> ClubLibrary.places("b", all.map { it.it }).map { Place(it.userId, ClubLibrary.placeText(it)) } }
    @Test fun `says where you are like the website`() = replay<Copy?, String?>("club-library-yours") { ClubLibrary.yourPlaceText(it?.it) }

    @Serializable
    private data class Pages(val ebook: String, val audiobook: String)

    @Test fun `knows where its editions are`() = replay<Pages, Pages>("club-library-pages") { Pages(ClubLibrary.standardEbooksPage(it.ebook), ClubLibrary.librivoxPage(it.audiobook)) }
    @Test fun `says what free means like the website`() = replay<String, String>("club-library-notes") { if (it == "free") ClubLibrary.FREE_NOTE else ClubLibrary.ADD_NOTE }
    @Test fun `says on its tile how many are free like the website`() = replay<Int, String>("club-library-tile") { ClubWords.library(it) }
}
