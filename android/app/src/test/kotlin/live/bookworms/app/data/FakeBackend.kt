package live.bookworms.app.data

import android.net.Uri
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.key
import io.github.jan.supabase.postgrest.from
import java.time.Duration
import java.time.Instant
import java.time.OffsetDateTime
import java.time.ZoneId
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import live.bookworms.app.clubs.SHARED
import live.bookworms.app.clubs.has
import live.bookworms.app.discover.suggestions
import live.bookworms.app.friends.on
import live.bookworms.app.library.label
import live.bookworms.app.library.row
import live.bookworms.app.search.authors
import live.bookworms.rules.AppVersions
import live.bookworms.rules.Author
import live.bookworms.rules.Badges
import live.bookworms.rules.BookGift
import live.bookworms.rules.BookPerson
import live.bookworms.rules.BookSeries
import live.bookworms.rules.BookSpeed
import live.bookworms.rules.BookTitles
import live.bookworms.rules.BookVote
import live.bookworms.rules.Bookplate
import live.bookworms.rules.Borrowing
import live.bookworms.rules.BuddyMember
import live.bookworms.rules.BuddyRead
import live.bookworms.rules.BuddyReads
import live.bookworms.rules.BuddyRole
import live.bookworms.rules.BuddySchedule
import live.bookworms.rules.BuddyWeek
import live.bookworms.rules.Cheer
import live.bookworms.rules.ClubGoal
import live.bookworms.rules.ClubLibrary
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubRoom
import live.bookworms.rules.ClubShowing
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.Coming
import live.bookworms.rules.Comment
import live.bookworms.rules.CopyState
import live.bookworms.rules.Days
import live.bookworms.rules.Discussion
import live.bookworms.rules.Dismissal
import live.bookworms.rules.Duel
import live.bookworms.rules.DuelMetric
import live.bookworms.rules.DuelStatus
import live.bookworms.rules.Favorites
import live.bookworms.rules.FinishGoal
import live.bookworms.rules.FinishTime
import live.bookworms.rules.FixState
import live.bookworms.rules.FixWeek
import live.bookworms.rules.FoundBook
import live.bookworms.rules.FreeToSend
import live.bookworms.rules.FriendBook
import live.bookworms.rules.FriendCopy
import live.bookworms.rules.FriendNotes
import live.bookworms.rules.GetACopy
import live.bookworms.rules.Given
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.GoalChoice
import live.bookworms.rules.GoalPace
import live.bookworms.rules.Guestbook
import live.bookworms.rules.HeardFrom
import live.bookworms.rules.HomeOrder
import live.bookworms.rules.InviteState
import live.bookworms.rules.Keepsake
import live.bookworms.rules.KeepsakeSpot
import live.bookworms.rules.Keepsakes
import live.bookworms.rules.LastHere
import live.bookworms.rules.Lending
import live.bookworms.rules.Loan
import live.bookworms.rules.LoanRequest
import live.bookworms.rules.MeetingTimes
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Moment
import live.bookworms.rules.MyCopy
import live.bookworms.rules.NoteKind
import live.bookworms.rules.Notification
import live.bookworms.rules.NotifyCategory
import live.bookworms.rules.NotifyChannel
import live.bookworms.rules.NotifyPrefs
import live.bookworms.rules.NumbersTeaser
import live.bookworms.rules.PaceGoal
import live.bookworms.rules.PageStatus
import live.bookworms.rules.PageTheme
import live.bookworms.rules.Passage
import live.bookworms.rules.Person
import live.bookworms.rules.PickVoteBook
import live.bookworms.rules.PictureLook
import live.bookworms.rules.PictureShape
import live.bookworms.rules.ProfileBookcase
import live.bookworms.rules.ProfileSpace
import live.bookworms.rules.Quest
import live.bookworms.rules.QuickRead
import live.bookworms.rules.Race
import live.bookworms.rules.ReadWhen
import live.bookworms.rules.ReaderNumbers
import live.bookworms.rules.ReceivedCheer
import live.bookworms.rules.ReportReason
import live.bookworms.rules.Reviews
import live.bookworms.rules.RoomLook
import live.bookworms.rules.Seen
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.SharedShelves
import live.bookworms.rules.ShelfAudience
import live.bookworms.rules.ShelfGoal
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.ShelfViewer
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Spot
import live.bookworms.rules.Suggestion
import live.bookworms.rules.SuggestionRow
import live.bookworms.rules.Superlatives
import live.bookworms.rules.ThemeBook
import live.bookworms.rules.Trophy
import live.bookworms.rules.Unlock
import live.bookworms.rules.UpcomingGoal
import live.bookworms.rules.VoteStatus
import live.bookworms.rules.VoteTurn
import live.bookworms.rules.Waiter
import live.bookworms.rules.Words
import live.bookworms.rules.WrapMonth

/** When something was changed in it. */
internal const val LATELY = "2026-12-31T12:00:00+00:00"

/** The service for tests of screens and models: set what it answers, then look at [asked]. */
class FakeBackend(start: Session = Session.SignedOut(), /** What's said in your chats. */ val chats: FakeChats = FakeChats()) : Backend, ChatBackend by chats {
    init {
        chats.service = this
    }

    override val session = MutableStateFlow(start)

    /** Every question, in order, such as "signIn sam@example.com". Passwords and codes stay out of it. */
    val asked: MutableList<String> = CopyOnWriteArrayList() // Asked from any thread, read from the test's.

    /** Runs before a question is answered. Throw here to fail it, or wait here to hold it up. */
    var before: suspend (question: String) -> Unit = {}

    /** Runs once a change is made, or once your tags or a book's quotes are read. Throw here to lose the answer, or wait here to have it come late. */
    var after: suspend (question: String) -> Unit = {}

    /** Another library than [books], such as an old one that arrives late. */
    var instead: () -> List<ShelfRow>? = { null }

    var method = SignInMethod.Code
    var switchedOn = Providers()
    var hasPassword = false
    var onboarded = true
    var me: Me? = Me("Sam", "sam")
    var books = listOf<ShelfRow>()
    var look = Look()
    var theme: SavedTheme? = null
    var glow = listOf<GlowBook>()
    var themeBook: GlowBook? = null
    var themeNote = ""
    var news = WhatsNew()
    var newest: AppVersions.Latest? = null
    var status = ""

    /** What your account has of your theme. */
    val worn get() = Worn(theme?.page ?: PageTheme(), theme?.appWide ?: true, themeBook, themeNote, look)

    internal suspend fun ask(question: String) {
        asked += question
        before(question)
    }

    internal suspend fun changing(question: String, change: () -> Unit) {
        ask(question)
        change()
        after(question)
    }

    fun signedInAs(userId: String = ME, email: String = "sam@example.com") {
        session.value = Session.SignedIn(userId, email, hasPassword)
    }

    override suspend fun signInMethod(email: String): SignInMethod {
        ask("signInMethod $email")
        return method
    }

    override suspend fun signIn(email: String, password: String) {
        ask("signIn $email")
        hasPassword = true
        signedInAs(email = email)
    }

    override suspend fun sendCode(email: String) = ask("sendCode $email")

    override suspend fun verify(email: String, code: String) {
        ask("verify $email")
        signedInAs(email = email)
    }

    override suspend fun setPassword(password: String) {
        ask("setPassword")
        hasPassword = true
        (session.value as? Session.SignedIn)?.let { session.value = it.copy(hasPassword = true) }
    }

    override suspend fun providers(): Providers {
        ask("providers")
        return switchedOn
    }

    override suspend fun openProvider(provider: Provider) = ask("openProvider $provider")

    override suspend fun returned(link: Uri) {
        ask("returned")
        signedInAs()
    }

    override suspend fun signOut() {
        try {
            ask("signOut")
        } catch (_: BackendError) {
            // The phone forgets you all the same.
        }
        session.value = Session.SignedOut()
    }

    override suspend fun isOnboarded(): Boolean {
        ask("isOnboarded")
        return onboarded
    }

    override suspend fun me(): Me? {
        ask("me")
        return me
    }

    override suspend fun completeProfile(username: String, displayName: String) {
        ask("completeProfile $username, $displayName")
        me = Me(displayName, username, me?.avatarUrl)
        onboarded = true
    }

    override suspend fun saveHeardFrom(answer: HeardFrom) = ask("saveHeardFrom ${answer.key}")

    /** The last file that was kept as your picture. */
    var picture: OwnPicture? = null

    override suspend fun setAvatar(file: OwnPicture?): String? {
        changing("setAvatar ${file?.name ?: "none"}") {
            picture = file
            val address = file?.let { "https://pictures.example/$ME/${it.name}" }
            me = me?.copy(avatarUrl = address)
            profile = profile.copy(avatarUrl = address)
        }
        return profile.avatarUrl
    }

    override suspend fun library(): List<ShelfRow> {
        ask("library")
        return instead() ?: books
    }

    override suspend fun news(): WhatsNew {
        ask("news")
        return news
    }

    override suspend fun newestApp(): AppVersions.Latest? {
        ask("newestApp")
        return newest
    }

    override suspend fun look(): Look {
        ask("look")
        return look
    }

    override suspend fun pageTheme(): SavedTheme? {
        ask("pageTheme")
        return theme
    }

    override suspend fun glowBooks(userId: String): List<GlowBook> {
        ask("glowBooks $userId")
        return glow
    }

    override suspend fun myTheme(userId: String): MyTheme {
        ask("myTheme")
        val seen = try {
            look()
        } catch (_: BackendError) {
            null
        }
        return MyTheme(worn.copy(look = seen), status, glow)
    }

    override suspend fun saveTheme(from: Worn, to: Worn) {
        val row = from.changes(to)
        if (row.isEmpty()) return
        changing("saveTheme $row") {
            theme = Json.decodeFromJsonElement<SavedTheme>(JsonObject(whole.encodeToJsonElement(theme ?: SavedTheme()).jsonObject + row.filterKeys { "theme_" !in it }))
            if ("theme_book_id" in row) {
                themeBook = to.book
                themeNote = row["theme_note"]?.jsonPrimitive?.contentOrNull.orEmpty()
                yourSpace = yourSpace.copy(themeBook = themeBook?.let { ThemeBook(SpaceBook(it.id, it.title, emptyList(), it.coverUrl), themeNote.ifEmpty { null }) })
            }
        }
    }

    /** Your page as you wrote it, besides its theme, and how others see your bookcase. */
    var myPage = MyPage()
    var pageBookcase = ProfileBookcase()
    var bookplate: Bookplate? = null

    override suspend fun myPage(): MyPage {
        ask("myPage")
        return myPage.copy(genres = profile.genres, bookplate = bookplate, name = profile.displayName)
    }

    override suspend fun savePage(from: MyPage, to: MyPage) {
        val row = from.changes(to)
        if (row.isEmpty()) return
        changing("savePage $row") {
            val set = if (to.status == myPage.status) myPage.statusAt else "2026-12-31T12:00:00Z".takeIf { to.status.isNotEmpty() }
            fun <T> new(column: String, value: T, old: T) = if (column in row) value else old
            myPage = MyPage(
                new("status_text", to.status, myPage.status), new("status_text", set, myPage.statusAt), new("status_text", to.pinned, myPage.pinned), myPage.top,
                Favorites(new("favorite_authors", to.favorites.authors, myPage.favorites.authors), new("favorite_series", to.favorites.series, myPage.favorites.series)), emptyList(),
                new("prompts", to.answers, myPage.answers), new("featured_review_id", to.reviewId, myPage.reviewId), new("featured_collection_id", to.shelfId, myPage.shelfId), new("panel_order", to.panels, myPage.panels),
            )
            yourSpace = yourSpace.copy(
                status = myPage.run { statusAt?.let { PageStatus(status, it, pinned) } }, panels = myPage.panels, favorites = myPage.favorites, prompts = myPage.answers,
                review = yourSpace.review.takeIf { myPage.reviewId != null }, shelf = yourSpace.shelf.takeIf { myPage.shelfId != null },
            )
        }
    }

    override suspend fun saveBookplate(plate: Bookplate?) = changing("saveBookplate ${plate?.stored}") { bookplate = plate }

    /** Of books that are on it, on your shelves or in the [catalog]. */
    override suspend fun saveTop(bookIds: List<String>) = changing("saveTop ${bookIds.joinToString()}") {
        val known = myPage.top + books.map { SpaceBook(it.bookId, it.book.title, it.book.authors, it.coverUrl) } + catalog.map { (id, book) -> SpaceBook(id, book.title, book.authors, book.coverUrl) }
        myPage = myPage.copy(top = bookIds.map { id -> known.first { it.id == id } })
        yourSpace = yourSpace.copy(topBooks = myPage.top)
    }

    override suspend fun pageBookcase(): ProfileBookcase {
        ask("pageBookcase")
        return pageBookcase
    }

    override suspend fun savePageBookcase(from: ProfileBookcase, to: ProfileBookcase) {
        val row = from.changes(to)
        if (row.isNotEmpty()) changing("savePageBookcase $row") {
            pageBookcase = ProfileBookcase(
                if ("bookcase_arrange" in row) to.arrange else pageBookcase.arrange, if ("bookcase_stack_series" in row) to.stackSeries else pageBookcase.stackSeries,
                if ("bookcase_show_dates" in row) to.showDates else pageBookcase.showDates, if ("bookcase_pinned" in row) to.pinned else pageBookcase.pinned,
            )
        }
    }

    override suspend fun saveLook(from: Look, to: Look) {
        val row = from.changes(to)
        if (row.isEmpty()) return
        changing("saveLook $row") { look = Json.decodeFromJsonElement<Look>(JsonObject(whole.encodeToJsonElement(look).jsonObject + row)) }
    }

    private val whole = Json { encodeDefaults = true }

    // Books. Each change is noted as it's asked, and shows in what's asked for next.

    var book: BookRow? = null
    var details: BookDetails? = BookDetails()
    var ratings = BookRatings()
    var stats = ReadingStats("2026-12-29")

    /** Your history, by month. One that isn't here has nothing in it. */
    var months = mapOf<String, ReadingHistory>()

    /** Your books in numbers, by what's asked for. A year that isn't here is answered like no year. */
    var numbers = mapOf<String?, ReaderNumbers>(null to THIS_YEAR, "all" to ALL_TIME)
    var teaser: NumbersTeaser? = null
    var speeds = listOf<BookSpeed>()
    var quickest = listOf<QuickRead>()
    var chapters = ChapterLists()
    var collects: Collects? = null
    /** Who of your people has the book you ask about, and in how many days they read it. What they thought is in [reviewed]. */
    var bookPeople = listOf<BookPerson>()
    var finishTimes = listOf<FinishTime>()
    var private = setOf<String>()
    var log = listOf<LogEvent>()
    var addedByMe = false
    var editions = listOf<AudibleEdition>()
    var timer: RunningTimer? = null
    var moment: String? = null

    /** What was logged, whole. */
    val logged = mutableListOf<NewLog>()

    /** The day it is for the database, and when. */
    var today = "2026-12-29"
    var now = "2026-12-29T12:00:00Z"

    private fun change(shelfId: String, to: (ShelfRow) -> ShelfRow) {
        if (books.none { it.id == shelfId }) throw BackendError(404, BackendError.GONE, "No such copy")
        books = books.map { if (it.id == shelfId) to(it).let { new -> if (new.status == it.status) new else new.copy(libraryPlace = 0, readPlace = 0, stackId = null, stackPlace = 0) }.copy(updatedAt = now) else it }
        comeApart()
    }

    override suspend fun book(bookId: String): BookRow? {
        ask("book $bookId")
        return book
    }

    override suspend fun details(bookId: String): BookDetails? {
        ask("details $bookId")
        return details
    }

    override suspend fun ratings(bookId: String): BookRatings {
        ask("ratings $bookId")
        return ratings
    }

    /** What the website draws, whatever it is of. */
    var drawn: ByteArray = byteArrayOf()

    /** Months to make a picture of, newest first. */
    var wraps: List<WrapMonth> = emptyList()

    override suspend fun picture(moment: Moment, shape: PictureShape, look: PictureLook, zone: ZoneId): ByteArray {
        ask("picture $moment ${shape.key} ${look.key}")
        return drawn.also { after("picture") }
    }

    override suspend fun monthWraps(zone: ZoneId): List<WrapMonth> {
        ask("monthWraps")
        return wraps
    }

    var quotes = BookQuotes()
    var clubsReading: List<ClubRead> = emptyList()

    override suspend fun quotes(bookId: String): BookQuotes {
        ask("quotes $bookId")
        return quotes.also { after("quotes") }
    }

    override suspend fun addQuote(bookId: String, quote: NewQuote) = changing("addQuote $bookId $quote") {
        quotes = quotes.copy(quotes = quotes.quotes + quote.saved("quote-${quotes.quotes.size + 1}"))
    }

    override suspend fun changeQuote(id: String, quote: NewQuote) = changing("changeQuote $id $quote") {
        quotes = quotes.copy(quotes = quotes.quotes.map { if (it.id == id) quote.saved(id).copy(pinned = it.pinned && !quote.onlyMe) else it })
    }

    override suspend fun pinQuote(id: String, pinned: Boolean) = changing("pinQuote $id $pinned") {
        quotes = quotes.copy(quotes = quotes.quotes.map { if (it.id == id) it.copy(pinned = pinned) else it })
    }

    override suspend fun deleteQuote(id: String) = changing("deleteQuote $id") { quotes = quotes.copy(quotes = quotes.quotes.filter { it.id != id }) }
    override suspend fun reportQuote(id: String, reason: ReportReason, details: String?) = ask("reportQuote $id ${reason.key} $details")

    override suspend fun clubsReading(bookId: String): List<ClubRead> {
        ask("clubsReading $bookId")
        return clubsReading
    }

    /** What you said in clubs, with where. */
    var posted = listOf<String>()
    override suspend fun postQuote(clubBookId: String, words: String, percent: Double, label: String?) = changing("postQuote $clubBookId $words $percent $label") { posted = posted + "$clubBookId $words $percent" }

    override suspend fun hasPosted(clubBookId: String, words: String, percent: Double): Boolean {
        ask("hasPosted $clubBookId $words $percent")
        return "$clubBookId $words $percent" in posted
    }

    private fun NewQuote.saved(id: String) = SavedQuote(id, ME, body, note, place.percent, place.label, if (onlyMe) "private" else "shelf", mine = true, username = "sam", displayName = "Sam")

    override suspend fun stats(zone: ZoneId): ReadingStats {
        ask("stats $zone")
        return stats.also { after("stats") }
    }

    override suspend fun history(month: String?, zone: ZoneId): ReadingHistory {
        ask("history $month")
        val which = month ?: today.take(7)
        return months[which] ?: ReadingHistory(which, today, minOf(which, months.keys.minOrNull() ?: which), "Nothing logged this month", "", emptyList())
    }

    override suspend fun fixDay(day: String, zone: ZoneId) {
        ask("fixDay $day $zone")
        fix(day, FixState.Fixed)
    }

    override suspend fun unfixDay(day: String) {
        ask("unfixDay $day")
        fix(day, FixState.Missed)
    }

    override suspend fun numbers(scope: String?, zone: ZoneId, reader: String?): ReaderNumbers {
        ask("numbers ${scope ?: "latest"}" + reader?.let { " of $it" }.orEmpty())
        return numbers[scope] ?: numbers.getValue(null)
    }

    override suspend fun numbersTeaser(zone: ZoneId, reader: String?): NumbersTeaser? {
        ask("numbersTeaser" + reader?.let { " of $it" }.orEmpty())
        return teaser
    }

    override suspend fun readingSpeeds(bookId: String?): List<BookSpeed> {
        ask("readingSpeeds ${bookId ?: "all"}")
        return speeds.filter { bookId == null || it.bookId == bookId }
    }

    override suspend fun quickestReads(): List<QuickRead> {
        ask("quickestReads")
        return quickest
    }

    private suspend fun fix(day: String, to: FixState) {
        stats = stats.copy(streakFix = stats.streakFix?.let { week -> FixWeek(week.days.map { if (it.date == day) it.copy(state = to) else it }, week.left + if (to == FixState.Fixed) -1 else 1) })
        after("fix $day")
    }

    override suspend fun chapters(bookId: String): ChapterLists {
        ask("chapters $bookId")
        return chapters
    }

    override suspend fun collects(bookId: String): Collects? {
        ask("collects $bookId")
        return collects
    }

    override suspend fun bookPeople(bookId: String): List<BookPerson> {
        ask("bookPeople $bookId")
        return bookPeople.filter { it.id !in blockedIds }
    }

    override suspend fun bookReviews(bookId: String): List<ReviewCard> {
        ask("bookReviews $bookId")
        return reviewed.filter { it.book.id == bookId && it.user.id !in blockedIds }.map(::replied).also { after("bookReviews") }
    }

    override suspend fun finishTimes(bookId: String): List<FinishTime> {
        ask("finishTimes $bookId")
        return finishTimes.filter { it.id !in blockedIds }
    }

    override suspend fun report(userId: String, reason: ReportReason, details: String?) = ask("report $userId ${reason.key} $details")

    override suspend fun privateIds(): Set<String> {
        ask("privateIds")
        return private
    }

    override suspend fun log(shelfId: String): List<LogEvent> {
        ask("log $shelfId")
        return log
    }

    override suspend fun saveLog(shelfId: String, log: NewLog) {
        ask("saveLog $shelfId ${log.format} ${log.percent}")
        logged += log
        val done = log.percent >= 100
        change(shelfId) {
            it.copy(
                percent = log.percent, status = if (done) "finished" else "reading", finishedOn = if (done) today else it.finishedOn, lastActiveAt = now,
                format = if (log.copy != null) log.format else it.format,
                totalPages = log.copy?.totalPages ?: it.totalPages, totalSeconds = log.copy?.totalSeconds ?: it.totalSeconds,
            )
        }
        val id = (this.log.maxOfOrNull { it.id } ?: 0) + 1
        this.log = listOf(LogEvent(id, log.format, log.percent, log.page, log.positionSeconds, log.chapter, log.note?.trim(), now, log.minutes)) + this.log
        after("saveLog $shelfId")
    }

    override suspend fun deleteLog(id: Long) {
        ask("deleteLog $id")
        log = log.filter { it.id != id }
        months = months.mapValues { (_, month) -> month.without(id).run { copy(days = days.filter { it.fixed || it.books.isNotEmpty() }) } }
        after("deleteLog")
    }

    /** The whole copy as it is, so [undo] can put it back. */
    override suspend fun undoPoint(shelfId: String): JsonElement? {
        ask("undoPoint $shelfId")
        return books.find { it.id == shelfId }?.let { Json.encodeToJsonElement(it) }
    }

    override suspend fun undo(shelfId: String, point: JsonElement) {
        ask("undo $shelfId")
        change(shelfId) { Json.decodeFromJsonElement(point) }
        books = books.map { if (it.id == shelfId) Json.decodeFromJsonElement<ShelfRow>(point).copy(updatedAt = now) else it }
    }

    override suspend fun setStatus(shelfId: String, status: String) {
        ask("setStatus $shelfId $status")
        change(shelfId) {
            it.copy(status = status, finishedOn = if (status == "want_to_read") null else if (status == "finished") it.finishedOn ?: today else it.finishedOn)
        }
        after("setStatus $shelfId")
    }

    override suspend fun finishEarlier(shelfId: String, day: String?) {
        ask("finishEarlier $shelfId $day")
        change(shelfId) { it.copy(status = "finished", percent = 100.0, finishedOn = day) }
    }

    override suspend fun saveCopy(shelfId: String, changes: List<CopyChange>) {
        ask("saveCopy $shelfId ${changes.joinToString()}")
        change(shelfId) { changes.fold(it) { row, change -> change.on(row) } }
    }

    override suspend fun setPrivate(shelfId: String, on: Boolean) {
        ask("setPrivate $shelfId $on")
        private = if (on) private + shelfId else private - shelfId
        if (on) lendingBecomes(shelfId) { if (it.loan == null) null else it.copy(on = false, waiting = emptyList()) }
        after("setPrivate $shelfId")
    }

    override suspend fun removeCopy(shelfId: String) {
        ask("removeCopy $shelfId")
        books = books.filter { it.id != shelfId }
        comeApart()
    }

    override suspend fun addedByMe(bookId: String): Boolean {
        ask("addedByMe $bookId")
        return addedByMe
    }

    override suspend fun setComicKind(bookId: String, kind: String) = ask("setComicKind $bookId $kind")

    var covers = emptyList<CoverOption>()

    /** The cover pictures of yours that are kept. */
    val pictures = mutableListOf<String>()

    override suspend fun coverOptions(bookId: String): List<CoverOption> {
        ask("coverOptions $bookId")
        return covers
    }

    override suspend fun chooseCover(bookId: String, coverUrl: String?) {
        ask("chooseCover $bookId $coverUrl")
        books = books.map { if (it.bookId == bookId) it.copy(ownCoverUrl = coverUrl) else it }
        after("chooseCover $bookId $coverUrl")
    }

    override suspend fun uploadCover(bookId: String, jpeg: ByteArray): String {
        ask("uploadCover $bookId ${jpeg.size}")
        return "https://made-up.supabase.co/storage/v1/object/public/covers/$ME/$bookId-${pictures.size + 1}.jpg".also {
            pictures += it
            after("uploadCover $bookId")
        }
    }

    override suspend fun tidyCovers() {
        ask("tidyCovers")
        pictures.retainAll(books.mapNotNull { it.ownCoverUrl }.toSet())
    }

    override suspend fun findAudible(bookId: String, words: String): List<AudibleEdition> {
        ask("findAudible $bookId $words")
        return editions
    }

    override suspend fun useAudible(bookId: String, asin: String) {
        ask("useAudible $bookId $asin")
        after("useAudible $bookId $asin")
    }

    override suspend fun saveChapters(bookId: String, kind: ChapterKind, lines: String, totalPages: Int?, audioLength: String?): Int {
        ask("saveChapters $bookId ${kind.key} $totalPages $audioLength")
        after("saveChapters $bookId")
        return lines.lines().count { it.isNotBlank() }
    }

    override suspend fun timer(): RunningTimer? {
        ask("timer")
        return timer
    }

    override suspend fun startTimer(shelfId: String) {
        ask("startTimer $shelfId")
        val row = books.first { it.id == shelfId }
        timer = RunningTimer(shelfId, row.bookId, row.book.title, row.book.authors.firstOrNull(), now, null, 0)
    }

    override suspend fun pauseTimer() {
        ask("pauseTimer")
        timer = timer?.copy(pausedAt = now)
        after("pauseTimer")
    }

    override suspend fun resumeTimer() {
        ask("resumeTimer")
        timer = timer?.copy(pausedAt = null)
        after("resumeTimer")
    }

    override suspend fun discardTimer() {
        ask("discardTimer")
        timer = null
        after("discardTimer")
    }

    override suspend fun finishMoment(): String? {
        ask("finishMoment")
        return moment.also { after("finishMoment") }
    }

    override suspend fun saveFinishMoment(key: String) = changing("saveFinishMoment $key") { moment = key }

    // Settings and your account

    var profile = Profile("sam", "Sam")
    var settings: AccountSettings? = AccountSettings()
    var data = "{}"
    var reports: Int? = null
    var withApple = false
    val feedback: MutableList<Feedback> = CopyOnWriteArrayList()

    override suspend fun profile(): Profile {
        ask("profile")
        return profile
    }

    override suspend fun saveProfile(changes: ProfileChanges) {
        val said = listOfNotNull(
            changes.username?.let { "username=$it" }, changes.displayName?.let { "name=$it" }, changes.bio?.let { "bio=$it" },
            changes.genres?.let { "genres=${it.joinToString("+")}" }, changes.filterProfanity?.let { "filter=$it" },
        )
        changing("saveProfile ${said.joinToString()}") {
            profile = changes.on(profile)
            me = me?.copy(displayName = profile.displayName, username = profile.username, filterProfanity = profile.filterProfanity)
        }
    }

    override suspend fun settings(): AccountSettings? {
        ask("settings")
        return settings
    }

    override suspend fun saveSetting(column: String, value: JsonPrimitive) = changing("saveSetting $column ${value.contentOrNull}") {
        val row = Json.encodeToJsonElement(settings ?: AccountSettings()).jsonObject
        settings = Json.decodeFromJsonElement<AccountSettings>(JsonObject(row + (column to value)))
    }

    override suspend fun saveNotify(category: NotifyCategory, channel: NotifyChannel, on: Boolean) = changing("saveNotify ${category.key} ${channel.key} $on") {
        val had = settings ?: AccountSettings()
        settings = had.copy(notify = NotifyPrefs(had.notify).with(category, channel, on))
    }

    override suspend fun saveTimeZone(zone: String) = changing("timeZone $zone") { settings = (settings ?: AccountSettings()).copy(timeZone = zone) }

    override suspend fun myData(): ByteArray {
        ask("myData")
        return data.encodeToByteArray()
    }

    override suspend fun sendFeedback(feedback: Feedback) = changing("sendFeedback") { this.feedback += feedback }

    var invitation = Invitation(hasLogged = false, done = false)

    override suspend fun invitation(): Invitation {
        ask("invitation")
        return invitation.also { after("invitation") }
    }

    /** Make it yours was open once, so it doesn't come by itself. */
    var madeItYours = true

    override suspend fun hadMakeItYours(): Boolean {
        ask("hadMakeItYours")
        return madeItYours
    }

    override suspend fun sawMakeItYours() = changing("sawMakeItYours") { madeItYours = true }

    override suspend fun closeInvitation() = changing("closeInvitation") { invitation = invitation.copy(done = true) }

    override suspend fun joinedWithApple(): Boolean {
        ask("joinedWithApple")
        return withApple
    }

    override suspend fun openReports(): Int? {
        ask("openReports")
        return reports
    }

    override suspend fun deleteAccount() = changing("deleteAccount") {}

    // Finding books. What's added shows in the library asked for next.

    /** What a search finds, by the words typed. */
    var found: (query: String) -> List<FoundBook> = { emptyList() }
    var foundAtOnce: (query: String) -> List<FoundBook> = { emptyList() }
    var foundAuthors: (query: String) -> List<Author> = { emptyList() }
    var foundComics: (query: String) -> FoundComics = { FoundComics() }
    var foundSeries: (query: String) -> List<BookSeries> = { emptyList() }
    var seriesOf: (name: String) -> SeriesAnswer = { SeriesAnswer() }
    var author = AuthorAnswer()
    var rows = listOf<SuggestionRow>()
    var quickRows = listOf<SuggestionRow>()
    var alike = listOf<SuggestionRow>()
    var taste = Taste()
    var awards = listOf<AwardSummary>()
    var award: AwardAnswer? = null
    var copies: GetACopy? = null
    var gift: BookGift? = null
    var vote: PickVote? = null
    var collectsAdded: Collects? = null
    var issues = listOf<ComicPage>()
    var marked = 0
    var imports = Imports()
    var export: ReadExport? = null
    var counted: (rows: List<JsonObject>) -> ImportCount = { ImportCount(added = it.size) }

    /** The catalog's books by id, for [shelve] to know what it's adding. */
    val catalog = mutableMapOf<String, FoundBook>()

    /** What was turned down, by its key. */
    val dismissed = mutableMapOf<String, Dismissal>()

    override suspend fun searchBooks(query: String, quick: Boolean): List<FoundBook> {
        ask("searchBooks $query${if (quick) " quick" else ""}")
        return if (quick) foundAtOnce(query) else found(query)
    }

    override suspend fun searchAuthors(query: String): List<Author> {
        ask("searchAuthors $query")
        return foundAuthors(query)
    }

    override suspend fun searchComics(query: String): FoundComics {
        ask("searchComics $query")
        return foundComics(query)
    }

    override suspend fun searchSeries(query: String): List<BookSeries> {
        ask("searchSeries $query")
        return foundSeries(query)
    }

    override suspend fun seriesBooks(name: String, author: String?): SeriesAnswer {
        ask("seriesBooks $name $author")
        return seriesOf(name)
    }

    override suspend fun authorPage(name: String, key: String?): AuthorAnswer {
        ask("authorPage $name $key")
        return author
    }

    override suspend fun setFavoriteAuthor(name: String, favorite: Boolean) {
        ask("setFavoriteAuthor $name $favorite")
        author = author.copy(favorite = favorite)
        after("setFavoriteAuthor $name")
    }

    override suspend fun addToCatalog(book: FoundBook): String {
        ask("addToCatalog ${book.title}")
        return (book.bookId ?: "cat-${book.title}").also { catalog[it] = book }
    }

    override suspend fun shelve(bookId: String, status: String, pages: Int?): String? {
        ask("shelve $bookId $status $pages")
        val isNew = books.none { it.bookId == bookId }
        if (isNew) {
            val known = catalog[bookId] ?: FoundBook(book?.title ?: bookId, authors = book?.authors.orEmpty())
            val done = status == "finished"
            books = listOf(
                ShelfRow(
                    id = "copy-$bookId", status = status, totalPages = pages, percent = if (done) 100.0 else 0.0, finishedOn = today.takeIf { done }, updatedAt = now,
                    book = ShelfRow.Book(bookId, known.title, known.authors, known.coverUrl, pageCount = known.pageCount),
                ),
            ) + books
            // Who recommended it hears of that, and it's answered.
            notesToYou = notesToYou.map { if (it.kind == NoteKind.Recommend && it.book?.id == bookId) it.copy(added = true) else it }
        }
        after("shelve $bookId")
        return "copy-$bookId".takeIf { isNew }
    }

    override suspend fun refreshCovers(): Int {
        ask("refreshCovers")
        return 0
    }

    override suspend fun discover(quick: Boolean, genre: String?, length: String?): List<SuggestionRow> {
        ask("discover${if (quick) " quick" else ""}${genre?.let { " $it" }.orEmpty()}${length?.let { " $it" }.orEmpty()}")
        return if (quick) quickRows else rows
    }

    override suspend fun moreLike(book: MoreLike): List<SuggestionRow> {
        ask("moreLike ${book.title}")
        return alike
    }

    override suspend fun dismiss(item: Suggestion, why: Dismissal) {
        ask("dismiss ${item.key} $why")
        dismissed[item.key] = why
        after("dismiss ${item.key}")
    }

    override suspend fun bringBack(key: String) {
        ask("bringBack $key")
        dismissed -= key
        after("bringBack $key")
    }

    override suspend fun taste(): Taste {
        ask("taste")
        return taste
    }

    override suspend fun saveTaste(taste: Taste) {
        ask("saveTaste")
        this.taste = taste
        after("saveTaste")
    }

    override suspend fun awards(): List<AwardSummary> {
        ask("awards")
        return awards
    }

    override suspend fun award(slug: String, category: String?, winners: Boolean, decade: Int?): AwardAnswer {
        ask("award $slug $category ${if (winners) "winners" else "years"} $decade")
        return award ?: throw BackendError(404, "website", "No such award")
    }

    override suspend fun copies(bookId: String, print: Boolean): GetACopy? {
        ask(if (print) "copies $bookId print" else "copies $bookId")
        return copies
    }

    override suspend fun gift(bookId: String, username: String): BookGift? {
        ask("gift $bookId to $username")
        return gift
    }

    override suspend fun pickVote(): PickVote? {
        ask("pickVote")
        return vote
    }

    override suspend fun startPickVote(books: List<String>, hours: Int): PickVote {
        ask("startPickVote $books $hours")
        val up = books.map { id -> PickVoteBook(id, this.books.first { it.bookId == id }.book.title, votes = 0) }
        val closes = OffsetDateTime.parse(now).plusHours(hours.toLong()).toString()
        return PickVote("abc123", "Sam", closes, closed = false, books = up).also {
            vote = it
            after("startPickVote")
        }
    }

    override suspend fun closePickVote(code: String) {
        ask("closePickVote $code")
        vote = vote?.copy(closed = true)
        after("closePickVote $code")
    }

    override suspend fun deletePickVote(code: String) {
        ask("deletePickVote $code")
        vote = null
        after("deletePickVote $code")
    }

    override suspend fun addComic(issue: ComicIssue): AddedComic {
        ask("addComic ${issue.metronId}")
        val id = "comic-${issue.metronId}"
        catalog[id] = FoundBook(issue.title, coverUrl = issue.coverUrl)
        return AddedComic(id, collects = collectsAdded)
    }

    override suspend fun comicIssues(series: ComicSeries, page: Int): ComicPage {
        ask("comicIssues ${series.metronSeriesId} $page")
        return issues.getOrNull(page - 1) ?: ComicPage(emptyList())
    }

    override suspend fun addSeries(series: ComicSeries, status: String, through: Double?, finishedOn: String?): Int {
        ask("addSeries ${series.metronSeriesId} $status $through $finishedOn")
        after("addSeries ${series.metronSeriesId}")
        return marked
    }

    override suspend fun imports(): Imports {
        ask("imports")
        return imports
    }

    override suspend fun readExport(name: String, file: ByteArray): ReadExport {
        ask("readExport $name ${file.size}")
        return export ?: throw BackendError(422, "website", "Not an export", forReader = "That doesn't look like an export.")
    }

    override suspend fun startImport(source: ImportSource, fileName: String, total: Int): String {
        ask("startImport ${source.key} $fileName $total")
        imports = imports.copy(imports = listOf(ImportRecord("import-1", source.key, fileName, createdAt = now)) + imports.imports)
        return "import-1"
    }

    override suspend fun importRows(importId: String, rows: List<JsonObject>, wantToRead: Boolean, reviews: Boolean): ImportCount {
        ask("importRows $importId ${rows.size} $wantToRead $reviews")
        val count = counted(rows)
        after("importRows $importId")
        return count
    }

    override suspend fun finishImport(importId: String) = ask("finishImport $importId")

    override suspend fun undoImport(importId: String) {
        ask("undoImport $importId")
        imports = imports.copy(imports = imports.imports.map { if (it.id == importId) it.copy(undoneAt = now) else it })
        after("undoImport $importId")
    }

    override suspend fun resolveCheck(id: String, keep: Boolean) {
        ask("resolveCheck $id $keep")
        imports = imports.copy(checks = imports.checks.filter { it.id != id })
        after("resolveCheck $id")
    }

    // Your library as a whole

    var tags = mapOf<String, List<String>>()

    /** The catalog's books of a series and its key, by the series' number. */
    var inSeries = mapOf<String, Pair<String, List<MissingBook>>>()

    /** What each turn of looking for genres answers. */
    var genreFills = ArrayDeque<GenreFill>()
    var file = byteArrayOf()

    override suspend fun tags(): Map<String, List<String>> {
        ask("tags")
        return tags.also { after("tags") }
    }

    override suspend fun addTag(shelfId: String, tag: String) {
        ask("addTag $shelfId $tag")
        tags = tags + (shelfId to tags[shelfId].orEmpty() + tag)
        after("addTag $shelfId")
    }

    override suspend fun removeTag(shelfId: String, tag: String) {
        ask("removeTag $shelfId $tag")
        tags = tags + (shelfId to tags[shelfId].orEmpty() - tag)
        after("removeTag $shelfId")
    }

    override suspend fun booksOfSeries(seriesIds: List<String>): Map<String, List<MissingBook>> {
        ask("booksOfSeries ${seriesIds.sorted().joinToString()}")
        return seriesIds.mapNotNull(inSeries::get).toMap()
    }

    override suspend fun findGenres(): GenreFill {
        ask("findGenres")
        return genreFills.removeFirst()
    }

    /** How your bookcase is built. */
    var built = ShelfLook()

    /** The keepsakes your stamps come with. */
    var earned = emptyList<Keepsake>()

    override suspend fun bookcase(): Bookcase {
        ask("bookcase")
        return Bookcase(built, earned).also { after("bookcase") }
    }

    override suspend fun saveShelfStyle(style: ShelfStyle) {
        ask("saveShelfStyle ${style.key}")
        built = built.copy(style = style)
        after("saveShelfStyle ${style.key}")
    }

    override suspend fun saveShelfLook(look: ShelfLook, before: List<Keepsake>?): List<Keepsake>? {
        ask("saveShelfLook ${look.style.key} ${look.back.key} ${look.edge.key}" + if (before != null) look.keepsakes.joinToString("") { " ${it.key}" } else "")
        val out = before?.let { Keepsakes.shown(built.keepsakes, it, look.keepsakes) }
        built = look.copy(keepsakes = out ?: built.keepsakes, spots = built.spots)
        after("saveShelfLook")
        return out
    }

    override suspend fun moveKeepsake(keepsake: Keepsake, spot: KeepsakeSpot?) {
        val what = "moveKeepsake ${keepsake.key} " + (spot?.run { listOfNotNull(section, before, order).joinToString(" ") } ?: "anywhere")
        ask(what)
        built = built.moving(keepsake, spot)
        after(what)
    }

    override suspend fun putAway(keepsake: Keepsake) {
        ask("putAway ${keepsake.key}")
        built = built.copy(keepsakes = built.keepsakes - keepsake)
        after("putAway ${keepsake.key}")
    }

    /** What each ask for your covers' colors answers. */
    val spines = ArrayDeque<SpineAnswer>()

    override suspend fun spineColors(reader: String?): SpineAnswer {
        ask("spineColors" + reader?.let { " of $it" }.orEmpty())
        return spines.removeFirstOrNull() ?: SpineAnswer(emptyMap(), 0)
    }

    /** How many books move before the connection is lost. */
    var movesUntil = Int.MAX_VALUE

    override suspend fun moveBooks(shelfIds: List<String>, status: String): Moves {
        ask("moveBooks ${shelfIds.joinToString(",")} $status")
        val done = shelfIds.take(movesUntil).mapNotNull { id ->
            books.find { it.id == id }?.let { before ->
                change(id) { it.copy(status = status, finishedOn = null, percent = if (status == "finished") 100.0 else it.percent) }
                MovedBook(id, Json.encodeToJsonElement(before))
            }
        }
        if (done.isEmpty()) throw BackendError(404, BackendError.GONE, "None of these copies is there")
        after("moveBooks")
        return Moves(done, if (shelfIds.size > movesUntil) BackendError(null, "offline", "No answer") else null)
    }

    override suspend fun undoMoves(moves: List<MovedBook>) {
        ask("undoMoves ${moves.joinToString(",") { it.id }}")
        for (move in moves.reversed()) books = books.map { if (it.id == move.id) Json.decodeFromJsonElement<ShelfRow>(move.point) else it }
        after("undoMoves")
    }

    override suspend fun setFormat(shelfIds: List<String>, format: String?) {
        ask("setFormat ${shelfIds.joinToString(",")} $format")
        books = books.map { if (it.id in shelfIds) it.copy(format = format, updatedAt = now) else it }
        after("setFormat")
    }

    override suspend fun removeCopies(shelfIds: List<String>) {
        ask("removeCopies ${shelfIds.joinToString(",")}")
        books = books.filter { it.id !in shelfIds }
        comeApart()
        after("removeCopies")
    }

    // The shelves you make

    var mine = listOf<MyShelf>()

    private fun shelf(id: String, change: (MyShelf) -> MyShelf) {
        if (mine.none { it.id == id }) throw BackendError(404, BackendError.GONE, "No such shelf")
        mine = mine.map { if (it.id == id) change(it) else it }
    }

    private fun named(name: String, but: String? = null) {
        if (mine.any { it.id != but && it.name.equals(name, ignoreCase = true) }) throw BackendError(409, "23505", "duplicate key")
    }

    override suspend fun shelves(): List<MyShelf> {
        ask("shelves")
        return mine.map { shelf -> shelf.copy(books = shelf.books.filter { id -> books.any { it.id == id } }) }.also { after("shelves") }
    }

    override suspend fun addShelf(name: String): String {
        ask("addShelf $name")
        named(name)
        return "shelf-$name".also {
            mine += MyShelf(it, name)
            after("addShelf")
        }
    }

    override suspend fun changeShelf(id: String, name: String, description: String?) {
        ask("changeShelf $id $name $description")
        named(name, but = id)
        shelf(id) { it.copy(name = name, description = description) }
        after("changeShelf")
    }

    override suspend fun changeAudience(id: String, key: String) {
        ask("changeAudience $id $key")
        shelf(id) { it.copy(audience = key) }
        after("changeAudience")
    }

    override suspend fun numberShelf(id: String, on: Boolean) = changing("numberShelf $id $on") { shelf(id) { it.copy(numbered = on) } }

    override suspend fun removeShelf(id: String) {
        ask("removeShelf $id")
        mine = mine.filter { it.id != id }
        after("removeShelf")
    }

    override suspend fun putOnShelf(id: String, shelfIds: List<String>): List<String> {
        ask("putOnShelf $id ${shelfIds.joinToString(",")}")
        var added = emptyList<String>()
        shelf(id) { shelf ->
            // The database says the same of a copy that isn't there as of a shelf.
            if (shelfIds.any { copy -> books.none { it.id == copy } }) throw BackendError(404, BackendError.GONE, "No such copy")
            added = shelfIds - shelf.books.toSet()
            shelf.copy(books = added + shelf.books)
        }
        after("putOnShelf")
        return added
    }

    override suspend fun takeOffShelf(id: String, shelfIds: List<String>): List<ShelfPlace> {
        ask("takeOffShelf $id ${shelfIds.joinToString(",")}")
        val entries = shelfPages.find { it.id == id }?.books.orEmpty().associateBy { it.copyId }
        val places = mine.find { it.id == id }?.books.orEmpty().withIndex().filter { it.value in shelfIds }.map { (at, copy) -> ShelfPlace(copy, entries[copy]?.note, entries[copy]?.suggestedBy?.id, at, "$itIs") }
        mine = mine.map { if (it.id == id) it.copy(books = it.books - shelfIds.toSet()) else it }
        shelfPages = shelfPages.map { page -> if (page.id == id) page.copy(books = page.books.filter { it.copyId !in shelfIds }) else page }
        after("takeOffShelf")
        return places
    }

    override suspend fun putBackOnShelf(id: String, places: List<ShelfPlace>): List<String> {
        ask("putBackOnShelf $id ${places.joinToString(",") { it.shelfId }}")
        var added = emptyList<String>()
        shelf(id) { shelf ->
            if (places.any { place -> books.none { it.id == place.shelfId } }) throw BackendError(404, BackendError.GONE, "No such copy")
            added = places.map { it.shelfId } - shelf.books.toSet()
            shelf.copy(books = shelf.books.toMutableList().apply { for (place in places) if (place.shelfId in added) add(place.position.coerceAtMost(size), place.shelfId) })
        }
        shelfPages = shelfPages.map { page -> if (page.id != id) page else page.copy(books = page.books + places.filter { it.shelfId in added }.map { place -> SharedShelf.Entry(place.shelfId, books.first { it.id == place.shelfId }.space(), place.note, place.suggestedBy?.let(::somebody)) }) }
        after("putBackOnShelf")
        return added
    }

    override suspend fun orderShelves(ids: List<String>) {
        ask("orderShelves ${ids.joinToString(",")}")
        mine = mine.sortedBy { ids.indexOf(it.id) }
        after("orderShelves")
    }

    override suspend fun orderBooks(id: String, shelfIds: List<String>) {
        ask("orderBooks $id ${shelfIds.joinToString(",")}")
        mine = mine.map { if (it.id == id) it.copy(books = it.books.sortedBy(shelfIds::indexOf)) else it }
        after("orderBooks")
    }

    // Goals. They come with the stats, worded as the website does.

    override suspend fun setYearGoal(year: Int, goal: GoalChoice?) {
        ask("setYearGoal $year ${goal?.text}")
        stats = if (year == stats.upcomingGoal?.year) stats.copy(upcomingGoal = UpcomingGoal(year, goal)) else
            stats.copy(goal = null, yearGoal = goal?.let { GoalPace(it.target, stats.yearGoal?.finished ?: 0, 0, 0, "on_track", 1.0, 2, it.unit) })
        if (goal != null && year == stats.goalPrompt) stats = stats.copy(goalPrompt = null)
        after("setYearGoal")
    }

    override suspend fun closeGoalPrompt(year: Int) = changing("closeGoalPrompt $year") { stats = stats.copy(goalPrompt = null) }

    override suspend fun saveDailyGoal(goal: DailyGoal) {
        ask("saveDailyGoal ${goal.pages} ${goal.unit} ${goal.minutes} ${goal.weekDays}")
        stats = stats.run {
            copy(dailyGoal = goal.pages ?: dailyGoal, dailyGoalUnit = goal.unit ?: dailyGoalUnit, dailyGoalMinutes = goal.minutes ?: dailyGoalMinutes, weekDaysGoal = goal.weekDays ?: weekDaysGoal)
        }
        after("saveDailyGoal")
    }

    override suspend fun setFinishBy(shelfId: String, day: String, remind: Boolean) {
        ask("setFinishBy $shelfId $day $remind")
        val book = books.find { it.id == shelfId } ?: throw BackendError(404, BackendError.GONE, "No such copy")
        stats = stats.copy(finishGoals = (stats.finishGoals.filter { it.userBookId != shelfId } + FinishGoal(shelfId, book.book.id, day, remind)).sortedBy { it.finishBy })
        after("setFinishBy")
    }

    override suspend fun removeFinishBy(shelfId: String) {
        ask("removeFinishBy $shelfId")
        stats = stats.copy(finishGoals = stats.finishGoals.filter { it.userBookId != shelfId || it.club != null })
        after("removeFinishBy")
    }

    override suspend fun saveShelfGoal(shelf: String?, name: String?, books: List<String>?, finishBy: String?): String {
        ask("saveShelfGoal $shelf $name ${books?.joinToString(",")} $finishBy")
        if (books.orEmpty().any { copy -> this.books.none { it.id == copy } }) throw BackendError(404, BackendError.GONE, "No such copy")
        if (shelf == null) named(name!!)
        val id = shelf ?: "shelf-$name".also { mine += MyShelf(it, name!!) }
        shelf(id) { had -> books?.let { new -> had.copy(books = new.filter { it !in had.books } + had.books.filter { it in new }) } ?: had }
        val goal = ShelfGoal(id, finishBy)
        stats = stats.copy(shelfGoals = if (stats.shelfGoals.any { it.shelfId == id }) stats.shelfGoals.map { if (it.shelfId == id) goal else it } else stats.shelfGoals + goal)
        after("saveShelfGoal")
        return id
    }

    override suspend fun removeShelfGoal(shelf: String) {
        ask("removeShelfGoal $shelf")
        stats = stats.copy(shelfGoals = stats.shelfGoals.filter { it.shelfId != shelf })
        after("removeShelfGoal")
    }

    override suspend fun savePaceGoal(goal: PaceGoal) {
        ask("savePaceGoal ${goal.unit.key} ${goal.from} ${goal.target} ${goal.endsOn}")
        stats = stats.copy(paceGoal = goal)
        after("savePaceGoal")
    }

    override suspend fun removePaceGoal() {
        ask("removePaceGoal")
        stats = stats.copy(paceGoal = null)
        after("removePaceGoal")
    }

    /** Home's cards as they're kept with your account. */
    var home = HomeOrder()

    override suspend fun homeOrder(): HomeOrder {
        ask("homeOrder")
        return home.also { after("homeOrder") }
    }

    override suspend fun saveHomeOrder(order: HomeOrder) {
        ask("saveHomeOrder ${order.stored.run { "${first.joinToString(",")}|${second.joinToString(",")}" }}")
        home = order
        after("saveHomeOrder")
    }

    override suspend fun orderLibrary(shelfIds: List<String>) {
        ask("orderLibrary ${shelfIds.joinToString(",")}")
        books = books.map { if (it.id in shelfIds) it.copy(libraryPlace = shelfIds.indexOf(it.id) + 1) else it }
        after("orderLibrary")
    }

    override suspend fun orderRead(shelfIds: List<String>) {
        ask("orderRead ${shelfIds.joinToString(",")}")
        books = books.map { if (it.id in shelfIds) it.copy(readPlace = shelfIds.indexOf(it.id) + 1) else it }
        after("orderRead")
    }

    // Stacks

    /** Your stacks' names by their id. */
    var stacks = mapOf<String, String>()

    /** What the website calls them now, where that's another name. */
    var automatic = mapOf<String, String>()

    /** As the database does when a book left its stack. */
    private fun comeApart() {
        val alone = stacks.keys.filter { id -> books.count { it.stackId == id } < 2 }.toSet()
        books = books.map { if (it.stackId in alone) it.copy(stackId = null, stackPlace = 0) else it }
        stacks = stacks - alone
    }

    override suspend fun stackNames(): Map<String, String> {
        ask("stackNames")
        return stacks
    }

    override suspend fun automaticStackNames(): Map<String, String> {
        val then = automatic
        ask("automaticStackNames")
        return stacks + then.filterKeys { it in stacks }
    }

    override suspend fun stackBooks(shelfIds: List<String>, name: String?, into: String?): String {
        ask("stackBooks ${shelfIds.joinToString(",")} $name $into")
        if (into != null && into !in stacks) throw BackendError(403, BackendError.GONE, "not your stack")
        val id = into ?: "stack-${asked.count { it.startsWith("stackBooks") }}-$name"
        if (into == null) stacks = stacks + (id to (name ?: "Stack"))
        books = books.map { if (it.id in shelfIds && it.stackId != id) it.copy(stackId = id, stackPlace = 0) else it }
        comeApart()
        after("stackBooks")
        return id
    }

    override suspend fun unstack(shelfIds: List<String>) {
        ask("unstack ${shelfIds.joinToString(",")}")
        books = books.map { if (it.id in shelfIds) it.copy(stackId = null, stackPlace = 0) else it }
        comeApart()
        after("unstack")
    }

    override suspend fun renameStack(id: String, name: String, automatic: Boolean) {
        ask("renameStack $id $name${if (automatic) " by itself" else ""}")
        if (id !in stacks) throw BackendError(404, BackendError.GONE, "No such stack")
        if (name.length !in 1..60) throw BackendError(400, "23514", "book_stacks_name_check")
        stacks = stacks + (id to name)
        after("renameStack")
    }

    override suspend fun removeStack(id: String) {
        ask("removeStack $id")
        books = books.map { if (it.stackId == id) it.copy(stackId = null, stackPlace = 0) else it }
        stacks = stacks - id
        after("removeStack")
    }

    override suspend fun orderStack(id: String, shelfIds: List<String>) {
        ask("orderStack $id ${shelfIds.joinToString(",")}")
        books = books.map { if (it.stackId == id && it.id in shelfIds) it.copy(stackPlace = shelfIds.indexOf(it.id) + 1) else it }
        after("orderStack")
    }

    // Other readers

    /** Everybody else on Book Worms. */
    var people = listOf<Someone>()

    /** Whom you're friends with, who asked you and whom you asked, by their ids. The id at the database is "f-" and theirs. */
    var friendIds = listOf<String>()
    var askedYou = listOf<String>()
    var youAsked = listOf<String>()
    var blockedIds = listOf<String>()
    var suggestedPeople = listOf<SuggestedFriend>()
    var readers = listOf<ReadingNow>()
    var friendsLogs = listOf<FriendLog>()
    var around = mapOf<String, String>()

    fun somebody(id: String) = people.first { it.person.id == id }.person
    private fun pairs(ids: List<String>) = ids.filter { it !in blockedIds }.map { Friendship("f-$it", somebody(it)) }

    override suspend fun friendships(): Friendships {
        ask("friendships")
        return Friendships(pairs(friendIds), pairs(askedYou), pairs(youAsked)).also { after("friendships") }
    }

    override suspend fun blockedPeople(): List<Person> {
        ask("blockedPeople")
        return blockedIds.map(::somebody)
    }

    override suspend fun suggestedFriends(): List<SuggestedFriend> {
        ask("suggestedFriends")
        return suggestedPeople.filter { it.person.id !in friendIds + askedYou + youAsked + blockedIds }
    }

    override suspend fun findPeople(words: String): List<Person> {
        ask("findPeople $words")
        return people.map { it.person }.filter { it.id !in blockedIds && (words.lowercase() in it.displayName.lowercase() || it.username.startsWith(words.lowercase())) }
    }

    override suspend fun readingNow(userIds: List<String>?): List<ReadingNow> {
        ask(if (userIds == null) "readingNow everybody" else "readingNow")
        return readers.filter { it.userId !in blockedIds && (userIds == null || it.userId in userIds) }
    }

    override suspend fun friendLogs(userIds: List<String>): List<FriendLog> {
        ask("friendLogs")
        return friendsLogs.filter { it.userId in userIds }
    }

    // What friends do

    /** What friends finished, rated or reviewed, and the replies under each, by its copy's id. */
    var reviewed = listOf<ReviewCard>()
    var replies = mapOf<String, List<Reply>>()
    var quotesSaved = listOf<QuoteSave>()
    var cheersGot = listOf<ReceivedCheer>()
    var clearedAt: String? = null

    private fun replied(card: ReviewCard): ReviewCard {
        val under = replies[card.id].orEmpty()
        return card.copy(replies = under.size, last = under.lastOrNull()?.takeIf { !card.waits }?.let { LastReply(it.author.id, it.author.displayName, it.body, it.at) })
    }

    override suspend fun reviewFeed(userIds: List<String>): List<ReviewCard> {
        ask("reviewFeed")
        return reviewed.filter { it.user.id in userIds && it.user.id !in blockedIds }.map(::replied).also { after("reviewFeed") }
    }

    override suspend fun quoteSaves(userIds: List<String>): List<QuoteSave> {
        ask("quoteSaves")
        return quotesSaved.filter { it.user.id in userIds && it.user.id !in blockedIds }
    }

    /** What friends earned. */
    var feats = listOf<EarnedTrophy>()

    override suspend fun trophyFeed(userIds: List<String>): List<EarnedTrophy> {
        ask("trophyFeed")
        return feats.filter { it.user.id in userIds && it.user.id !in blockedIds }
    }

    // Achievements

    /** How far each reader is, by their id. */
    var boards = mapOf<String, List<Trophy>>()

    /** What you earned and haven't seen. */
    var unseen = listOf<Unlock>()

    /** As the database does: nothing of whoever doesn't share their library with you. */
    override suspend fun trophies(userId: String): List<Trophy> {
        ask("trophies $userId")
        return boards[userId].orEmpty().takeIf { userId == ME || people.any { it.person.id == userId && it.seesShelf } }.orEmpty().also { after("trophies") }
    }

    override suspend fun newTrophies(): List<Unlock> {
        ask("newTrophies")
        return unseen.also { after("newTrophies") }
    }

    override suspend fun trophiesSeen() = changing("trophiesSeen") { unseen = emptyList() }

    override suspend fun pinTrophies(keys: List<String>) = changing("pinTrophies ${keys.joinToString(", ")}") {
        boards = boards + (ME to boards[ME].orEmpty().map { it.copy(pinned = it.key in keys) })
    }

    override suspend fun cheersReceived(days: Int, limit: Int): List<ReceivedCheer> {
        ask("cheersReceived $days $limit")
        return cheersGot.filter { it.from.id !in blockedIds }.take(limit)
    }

    override suspend fun cheersCleared(): String? {
        ask("cheersCleared")
        return clearedAt
    }

    override suspend fun clearCheers() = changing("clearCheers") {
        clearedAt = cheersGot.maxOfOrNull { it.at }
        reads("clearCheers") { it.isCheer }
    }

    override suspend fun cheer(on: Cheered, cheer: Cheer, give: Boolean) {
        val name = when (on) {
            is Cheered.Log -> "log ${on.id}"
            is Cheered.Review -> "review ${on.copyId}"
            is Cheered.Trophy -> "trophy ${on.id}"
            is Cheered.Shelf -> "shelf ${on.id}"
        }
        val mine = GivenCheer(cheer.key, ME)
        fun List<GivenCheer>.now() = if (give) this - mine + mine else this - mine
        changing("cheer $name ${cheer.key} $give") {
            when (on) {
                is Cheered.Log -> friendsLogs = friendsLogs.map { if (it.id == on.id) it.copy(cheers = it.cheers.now()) else it }
                is Cheered.Review -> reviewed = reviewed.map { if (it.id == on.copyId) it.copy(cheers = it.cheers.now()) else it }
                is Cheered.Trophy -> feats = feats.map { if (it.id == on.id) it.copy(cheers = it.cheers.now()) else it }
                is Cheered.Shelf -> pageBecomes(on.id) { it.copy(cheers = it.cheers.now()) }
            }
        }
    }

    override suspend fun review(copyId: String): ReviewThread? {
        ask("review $copyId")
        val card = reviewed.find { it.id == copyId && it.user.id !in blockedIds } ?: return null
        return ReviewThread(replied(card), replies[copyId].orEmpty()).also { after("review") }
    }

    /** Who you are to others. */
    var you = Person(ME, "sam", "Sam Rivers")

    /** What the database says against the next replies. */
    var refusesReplies: String? = null

    override suspend fun answer(copyId: String, words: String) {
        ask("answer $copyId $words")
        val refusal = refusesReplies ?: if (reviewed.none { it.id == copyId }) "review not found" else null
        if (refusal != null) throw BackendError(400, "P0001", "The reply wasn't taken", forReader = Reviews.replyError(refusal))
        val under = replies[copyId].orEmpty()
        replies = replies + (copyId to under + Reply("mine-${under.size}", you, words.trim(), "2026-12-31T12:00:00Z"))
        after("answer")
    }

    override suspend fun removeReply(id: String) {
        ask("removeReply $id")
        if (replies.values.flatten().none { it.id == id }) throw BackendError(404, BackendError.GONE, "No such reply of yours")
        replies = replies.mapValues { (_, under) -> under.filter { it.id != id } }
        after("removeReply")
    }

    override suspend fun reportReply(id: String, reason: ReportReason, details: String?) = ask("reportReply $id ${reason.key} $details")

    override suspend fun lastActive(userIds: List<String>): Map<String, String> {
        ask("lastActive")
        return around.filterKeys { it in userIds }
    }

    override suspend fun someone(username: String): Someone? {
        ask("someone $username")
        return people.find { it.person.username == username && it.person.id !in blockedIds }
            ?: me?.takeIf { it.username == username }?.let { Someone(Person(ME, it.username, it.displayName, it.avatarUrl), seesShelf = true, space = yourSpace, bookplate = bookplate) }
    }

    /** What you put on your own page, and what stands there of your books besides themselves. */
    var yourSpace = ProfileSpace()
    var yourReading: (TheirReading) -> TheirReading = { it }

    /** What they let you see, by their id. Nobody asks for somebody's who lets you see nothing. */
    var readings = mapOf<String, TheirReading>()

    /** Whose goal was asked for last. */
    var readingYear: Int? = null

    /** The website's photos of authors. One that isn't here it can't answer about. */
    var photos = mapOf<String, String?>()

    override suspend fun authorPhotos(names: List<String>): Map<String, String?> {
        ask("authorPhotos ${names.joinToString()}")
        return photos.filterKeys { it in names }
    }

    override suspend fun reading(userId: String, year: Int, zone: ZoneId): TheirReading {
        readingYear = year
        ask("reading $userId")
        return readings[userId] ?: if (userId == ME) yourReading(TheirReading(books, mine, bookcase = TheirBookcase().arranged(pageBookcase), summary = ReaderSummary(thisYear = 3, allTime = 31, streak = 4, daysThisWeek = 1), year = year)) else TheirReading()
    }

    /** The notes on each page, by whose it is, the newest first. */
    var guestbooks = mapOf<String, List<GuestbookNote>>()

    /** What the database says against the next notes. */
    var refusesNotes: String? = null
    private var signed = 0

    /** As the database does: the owner and those who see their library read them all, anybody else their own. */
    override suspend fun guestbook(userId: String): List<GuestbookNote> {
        ask("guestbook $userId")
        val sees = userId == ME || people.any { it.person.id == userId && it.seesShelf }
        return guestbooks[userId].orEmpty().filter { (sees && it.author?.id !in blockedIds) || it.author?.id == ME }
    }

    override suspend fun signGuestbook(userId: String, words: String) {
        ask("signGuestbook $userId $words")
        val refusal = refusesNotes ?: if (userId !in friendIds) "new row violates row-level security policy" else null
        if (refusal != null) throw BackendError(400, "P0001", "The note wasn't taken", forReader = Guestbook.error(refusal))
        guestbooks = guestbooks + (userId to listOf(GuestbookNote("signed-${signed++}", words.trim(), "2026-12-31T12:00:00Z", you)) + guestbooks[userId].orEmpty())
        after("signGuestbook")
    }

    override suspend fun removeNote(id: String) {
        ask("removeNote $id")
        if (guestbooks.values.flatten().none { it.id == id }) throw BackendError(404, BackendError.GONE, "No such note of yours")
        guestbooks = guestbooks.mapValues { (_, notes) -> notes.filter { it.id != id } }
        after("removeNote")
    }

    override suspend fun reportNote(id: String, reason: ReportReason, details: String?) = ask("reportNote $id ${reason.key} $details")

    override suspend fun addFriend(userId: String): Boolean {
        ask("addFriend $userId")
        if (people.first { it.person.id == userId }.takesRequests.not()) throw BackendError(403, "42501", "row-level security")
        val asks = userId !in askedYou && userId !in youAsked && userId !in friendIds
        if (userId in askedYou) friendIds += userId else if (asks) youAsked += userId
        askedYou -= userId
        after("addFriend")
        return asks
    }

    override suspend fun acceptFriend(friendshipId: String) {
        ask("acceptFriend $friendshipId")
        val id = friendshipId.removePrefix("f-")
        // A request that's accepted isn't one anymore, for the database either.
        if (id !in askedYou) throw BackendError(404, BackendError.GONE, "No such request")
        askedYou -= id
        friendIds += id
        after("acceptFriend")
    }

    override suspend fun endFriendship(friendshipId: String) = changing("endFriendship $friendshipId") {
        val id = friendshipId.removePrefix("f-")
        friendIds -= id
        askedYou -= id
        youAsked -= id
    }

    override suspend fun block(userId: String) = changing("block $userId") {
        blockedIds = listOf(userId) + (blockedIds - userId)
        friendIds -= userId
        askedYou -= userId
        youAsked -= userId
    }

    override suspend fun unblock(userId: String) = changing("unblock $userId") { blockedIds -= userId }

    /** What's new for you, the newest first, and how many of your chats have something new. */
    var notifications = listOf<Notification>()
    var chatsWaiting = 0
    private fun reads(question: String, which: (Notification) -> Boolean) {
        notifications = notifications.map { if (it.isUnread && which(it)) it.copy(readAt = "2026-12-31T12:00:00+00:00") else it }
        // Reading news of a cheer puts Home's cheers away, as the database does.
        if (notifications.any { it.isCheer && it.readAt == "2026-12-31T12:00:00+00:00" } && question != "clearCheers") clearedAt = cheersGot.maxOfOrNull { it.at }
    }

    override suspend fun notifications(most: Int): List<Notification> {
        ask("notifications $most")
        return notifications.sortedByDescending { it.updatedAt }.take(most).also { after("notifications $most") }
    }

    override suspend fun badges(): Badges {
        ask("badges")
        val waiting = notifications.filter { it.isUnread }
        return Badges(waiting.size, waiting.count(Seen.Friends::has), waiting.mapNotNull { it.clubId }.groupingBy { it }.eachCount(), chatsWaiting + chats.all.count { it.waits > 0 }).also { after("badges") }
    }

    override suspend fun markRead(ids: List<String>?): Int {
        val question = "markRead ${ids?.joinToString(" ") ?: "all"}"
        changing(question) { reads(question) { ids == null || it.id in ids } }
        return notifications.count { it.isUnread }
    }

    override suspend fun registerPhone(address: String, version: String) = ask("registerPhone $address $version")
    override suspend fun unregisterPhone(address: String) = ask("unregisterPhone $address")

    override suspend fun markSeen(where: Seen): Int {
        changing("markSeen $where") { reads("markSeen", where::has) }
        return notifications.count { it.isUnread }
    }

    var clubs = listOf<MyClub>()
    var clubCards = mapOf<String, ClubCard>()
    var invitations = listOf<ClubInvitation>()

    /** What each invite code opens. */
    var invites = mapOf<String, InvitePreview>()

    /** Clubs' own pages, by their ids. A club of [clubs] without one here has you alone in it. */
    var clubPages = mapOf<String, Club>()

    /** Who is where, by the book's id. */
    var places = mapOf<String, List<ClubPlace>>()
    var rooms = mapOf<String, ClubRoom>()
    var weeks = mapOf<String, List<Race.Week>>()
    private var declined = listOf<ClubInvitation>()

    override suspend fun myClubs(): List<MyClub> {
        ask("myClubs")
        return clubs
    }

    override suspend fun clubCards(): Map<String, ClubCard> {
        ask("clubCards")
        return clubCards
    }

    override suspend fun clubInvitations(): List<ClubInvitation> {
        ask("clubInvitations")
        return invitations
    }

    override suspend fun createClub(name: String, description: String?): String {
        changing("createClub $name, $description") { clubs = clubs + MyClub("club-$name", name, ClubRole.Owner, 1, description) }
        return "club-$name"
    }

    override suspend fun previewInvite(code: String): InvitePreview? {
        ask("previewInvite $code")
        return invites[code].also { after("previewInvite $code") }
    }

    /** What clubs are voting on or have up next. Who may share it is worked out here. */
    var showings = mapOf<String, ClubShowing>()

    /** The clubs where every member may. */
    var membersShare = setOf<String>()

    private fun mayShare(clubId: String) = clubs.any { it.id == clubId && (it.role.isAdmin || clubId in membersShare) }

    override suspend fun clubShowing(clubId: String): ClubShowing? {
        ask("clubShowing $clubId")
        return (if (clubs.any { it.id == clubId }) showings[clubId]?.copy(canShare = mayShare(clubId)) else null).also { after("clubShowing $clubId") }
    }

    override suspend fun shareClubLink(clubId: String): String {
        ask("shareClubLink $clubId")
        if (!mayShare(clubId)) throw BackendError(403, ClubCareBackend.NOT_YOURS, "club_share_not_allowed")
        return SHARED.also { after("shareClubLink $clubId") }
    }

    override suspend fun redeemInvite(code: String): String {
        ask("redeemInvite $code")
        val into = invites[code] ?: throw BackendError(404, ClubsBackend.NO_SUCH_INVITE, "Invalid or expired invite")
        if (clubs.none { it.id == into.clubId }) clubs = clubs + MyClub(into.clubId, into.name, into.role, into.members + 1, look = into.look)
        after("redeemInvite")
        return into.clubId
    }

    override suspend fun answerInvitation(id: String, accept: Boolean) {
        ask("answerInvitation $id $accept")
        val open = invitations.find { it.id == id } ?: throw BackendError(404, ClubsBackend.NO_SUCH_INVITE, "Invite not found")
        invitations = invitations - open
        if (accept) clubs = clubs + MyClub(open.clubId, open.club, ClubRole.Member, open.members + 1, open.description) else declined = declined + open
        after("answerInvitation")
    }

    override suspend fun undoDecline(id: String) {
        ask("undoDecline $id")
        val turned = declined.find { it.id == id } ?: throw BackendError(404, ClubsBackend.NO_SUCH_INVITE, "Invite not found")
        declined = declined - turned
        invitations = listOf(turned) + invitations
        after("undoDecline")
    }

    override suspend fun club(id: String): Club? {
        ask("club $id")
        val mine = clubs.find { it.id == id } ?: return null
        return clubPages[id] ?: Club(mine.id, mine.name, mine.role, mine.description, mine.look, listOf(ClubMember(ME, mine.role, "2026-12-01T10:00:00+00:00", me?.let { Person(ME, it.username, it.displayName, it.avatarUrl) })))
    }

    override suspend fun clubPlaces(clubBookId: String): List<ClubPlace> {
        ask("clubPlaces $clubBookId")
        return places[clubBookId].orEmpty()
    }

    override suspend fun clubRoom(id: String, zone: ZoneId): ClubRoom? {
        ask("clubRoom $id $zone")
        return rooms[id]
    }

    var superlatives = mapOf<String, Superlatives>()

    override suspend fun clubSuperlatives(id: String): Superlatives? {
        ask("clubSuperlatives $id")
        if (clubs.none { it.id == id }) return null
        return superlatives[id]?.let { it.copy(titles = it.titles.filter { title -> title.holders.none(blockedIds::contains) }) } ?: Superlatives(members = clubPages[id]?.members?.size ?: 0)
    }

    override suspend fun clubWeeks(id: String, zone: ZoneId): List<Race.Week> {
        ask("clubWeeks $id $zone")
        return weeks[id].orEmpty()
    }

    /** Who can be asked into each club. Whoever is in it, or was asked, can't. */
    var askable = mapOf<String, List<InviteOption>>()
    var pending = mapOf<String, List<PendingInvite>>()
    var links = mapOf<String, List<InviteLink>>()
    var clubReports = mapOf<String, List<ClubReport>>()

    /** The clubs whose chat is switched off. */
    var quietClubs = setOf<String>()

    private val yours = BackendError(403, ClubCareBackend.NOT_YOURS, "It isn't yours to change")

    private fun changesClub(id: String, change: (Club) -> Club) {
        val now = clubPages[id] ?: throw yours
        clubPages = clubPages + (id to change(now).also { next -> clubs = clubs.map { if (it.id == id) it.copy(name = next.name, role = next.role, members = next.members.size, description = next.description, look = next.look) else it } })
    }

    /** An admin's change to what the club reads. */
    private fun changesBooks(clubId: String, change: (Club) -> Club) = changesClub(clubId) { if (it.role.isAdmin) change(it) else throw yours }

    private fun clubOf(clubBookId: String) = clubPages.values.find { club -> (club.books + club.finished).any { it.id == clubBookId } }?.id ?: throw yours

    /** As the database does: the one before it is finished, and nothing happens to one that's current. */
    private fun Club.reads(book: ClubBook): Club = if (books.any { it.current && it.id == book.id }) this else copy(
        books = listOf(book.copy(current = true, startedAt = "2026-12-31T12:00:00+00:00")) + books.filter { !it.current && it.id != book.id },
        finished = books.filter { it.current }.map { it.copy(current = false) } + finished.filter { it.id != book.id },
    )

    override suspend fun startClubBook(clubBookId: String, finishBy: String?) = changing("startClubBook $clubBookId $finishBy") {
        changesBooks(clubOf(clubBookId)) { club -> club.reads((club.books + club.finished).first { it.id == clubBookId }.let { if (it.current) it else it.copy(finishBy = finishBy) }) }
    }

    override suspend fun finishClubBook(clubId: String, clubBookId: String) = changing("finishClubBook $clubId $clubBookId") {
        changesBooks(clubId) { club ->
            val book = club.books.find { it.id == clubBookId } ?: throw yours
            club.copy(books = club.books - book, finished = listOf(book.copy(current = false)) + club.finished)
        }
    }

    override suspend fun chooseClubBook(clubId: String, bookId: String, now: Boolean) = changing("chooseClubBook $clubId $bookId ${if (now) "now" else "next"}") {
        changesBooks(clubId) { club ->
            val book = (club.books + club.finished).find { it.book.id == bookId } ?: ClubBook("cb-$bookId", bookOf(bookId), current = false)
            when {
                now -> club.reads(book)
                book in club.books -> club
                else -> club.copy(books = listOf(book) + club.books, finished = club.finished - book)
            }
        }
    }

    /** As it's in the catalog, or in your library. */
    private fun bookOf(id: String): SpaceBook = books.find { it.book.id == id }?.book?.let { SpaceBook(it.id, it.title, it.authors, it.coverUrl) } ?: SpaceBook(id, id.removePrefix("cat-"))

    override suspend fun dropClubBook(clubId: String, clubBookId: String) = changing("dropClubBook $clubId $clubBookId") {
        changesBooks(clubId) { club -> club.copy(books = club.books - (club.upNext.find { it.id == clubBookId } ?: throw yours)) }
    }

    override suspend fun setClubFinishDay(clubBookId: String, day: String?) = changing("setClubFinishDay $clubBookId $day") {
        changesBooks(clubOf(clubBookId)) { club -> club.copy(books = club.books.map { if (it.id == clubBookId) it.copy(finishBy = day) else it }) }
    }

    override suspend fun addPastBooks(clubId: String, books: List<PastBook>): Int {
        var added = 0
        changing("addPastBooks $clubId " + books.joinToString { "${it.bookId} ${it.read.text() ?: "-"}" }) {
            changesBooks(clubId) { club ->
                books.fold(club) { now, (id, read) ->
                    val book = bookOf(id)
                    val same = { has: ClubBook -> has.book.id == id || BookTitles.key(has.book.title) == BookTitles.key(book.title) }
                    val waits = now.upNext.find(same)
                    if (waits == null && (now.books + now.finished).any(same)) now else now.also { added++ }.copy(
                        books = now.books - setOfNotNull(waits),
                        finished = (now.finished + (waits?.copy(finishBy = null) ?: ClubBook("cb-$id", book, current = false)).copy(read = read))
                            .sortedWith(compareByDescending(nullsFirst<Int>()) { it.read.year }),
                    )
                }
            }
        }
        return added
    }

    private fun changesFinished(clubId: String, id: String, change: (ClubBook) -> ClubBook?) = changesBooks(clubId) { club ->
        if (club.finished.none { it.id == id }) throw yours
        club.copy(finished = club.finished.mapNotNull { if (it.id == id) change(it) else it })
    }

    override suspend fun setReadWhen(clubId: String, clubBookId: String, read: ReadWhen) = changing("setReadWhen $clubId $clubBookId ${read.text() ?: "-"}") { changesFinished(clubId, clubBookId) { it.copy(read = read) } }

    override suspend fun setFavorite(clubBookId: String, on: Boolean) = changing("setFavorite $clubBookId $on") {
        val club = clubOf(clubBookId)
        changesFinished(club, clubBookId) { it.copy(favorite = on) }
        if (on) changesClub(club) { now -> now.copy(finished = now.finished.map { it.copy(favorite = it.id == clubBookId) }) }
    }

    override suspend fun removeFinished(clubId: String, clubBookId: String) = changing("removeFinished $clubId $clubBookId") { changesFinished(clubId, clubBookId) { null } }

    override suspend fun clubFinishDay(clubBookId: String): String? {
        ask("clubFinishDay $clubBookId")
        return clubPages.values.flatMap { it.books + it.finished }.find { it.id == clubBookId }?.finishBy
    }

    override suspend fun inviteOptions(clubId: String, words: String?): List<InviteOption> {
        ask("inviteOptions $clubId $words")
        val asked = pending[clubId].orEmpty().map { it.person.id }
        return askable[clubId].orEmpty().filter { if (words == null) it.friend else words.lowercase() in "${it.person.displayName} ${it.person.username}".lowercase() }
            .map { if (it.person.id in asked) it.copy(state = InviteState.Invited) else it }
    }

    override suspend fun pendingInvites(clubId: String): List<PendingInvite> {
        ask("pendingInvites $clubId")
        return pending[clubId].orEmpty()
    }

    override suspend fun inviteToClub(clubId: String, userId: String): String {
        changing("inviteToClub $clubId $userId") {
            pending = pending + (clubId to listOf(PendingInvite("asked-$userId", askable.getValue(clubId).first { it.person.id == userId }.person)) + pending[clubId].orEmpty())
        }
        return "asked-$userId"
    }

    override suspend fun cancelInvite(id: String) = changing("cancelInvite $id") {
        if (pending.values.flatten().none { it.id == id }) throw BackendError(404, ClubsBackend.NO_SUCH_INVITE, "this invite is no longer open")
        pending = pending.mapValues { (_, all) -> all.filter { it.id != id } }
    }

    override suspend fun inviteLinks(clubId: String): List<InviteLink> {
        ask("inviteLinks $clubId")
        return links[clubId].orEmpty()
    }

    override suspend fun makeInviteLink(clubId: String, role: ClubRole, until: Instant) = changing("makeInviteLink $clubId ${role.name} $until") {
        val made = links.values.sumOf { it.size } + 1
        links = links + (clubId to listOf(InviteLink("link-$made", "MADE%06d".format(made).replace('0', 'A').replace('1', 'B'), role, "$until", null, 0, false)) + links[clubId].orEmpty())
    }

    override suspend fun revokeInviteLink(id: String) = changing("revokeInviteLink $id") {
        if (links.values.flatten().none { it.id == id }) throw yours
        links = links.mapValues { (_, all) -> all.filter { it.id != id } }
    }

    override suspend fun describeClub(clubId: String, name: String, description: String?) = changing("describeClub $clubId $name, $description") { changesClub(clubId) { it.copy(name = name, description = description) } }

    override suspend fun saveClubLook(clubId: String, look: ClubLook, was: ClubLook) = changing("saveClubLook $clubId ${look.stored}") { changesClub(clubId) { it.copy(look = look) } }

    /** What you've earned is [earned], or it's out already. */
    override suspend fun saveClubRoom(clubId: String, look: RoomLook, was: RoomLook) = changing("saveClubRoom $clubId ${look.stored}") {
        changesClub(clubId) {
            if (look.keepsakes.any { one -> one !in RoomLook.choices(earned, it.room.keepsakes) }) throw BackendError(403, ClubCareBackend.NOT_YOURS, "keepsake not earned")
            it.copy(room = look)
        }
    }

    override suspend fun clubSwitches(clubId: String): Set<ClubSwitch> {
        ask("clubSwitches $clubId")
        return setOfNotNull(ClubSwitch.Chat.takeIf { clubId !in quietClubs }, ClubSwitch.Sharing.takeIf { clubId in membersShare }, ClubSwitch.Superlatives.takeIf { superlatives[clubId]?.on == true }).also { after("clubSwitches") }
    }

    override suspend fun setClubSwitch(clubId: String, which: ClubSwitch, on: Boolean) = changing("setClubSwitch $clubId $which $on") {
        when (which) {
            ClubSwitch.Chat -> quietClubs = if (on) quietClubs - clubId else quietClubs + clubId
            ClubSwitch.Sharing -> membersShare = if (on) membersShare + clubId else membersShare - clubId
            ClubSwitch.Superlatives -> superlatives += clubId to (superlatives[clubId] ?: Superlatives(members = clubPages[clubId]?.members?.size ?: 0)).copy(on = on)
        }
    }

    override suspend fun setClubRole(clubId: String, userId: String, role: ClubRole) = changing("setClubRole $clubId $userId ${role.name}") {
        changesClub(clubId) { club -> club.copy(members = club.members.map { if (it.userId == userId) it.copy(role = role) else it }) }
    }

    override suspend fun handOverClub(clubId: String, userId: String) = changing("handOverClub $clubId $userId") {
        changesClub(clubId) { club ->
            club.copy(role = ClubRole.Admin, members = club.members.map { if (it.userId == userId) it.copy(role = ClubRole.Owner) else if (it.role == ClubRole.Owner) it.copy(role = ClubRole.Admin) else it })
        }
    }

    override suspend fun takeOutOfClub(clubId: String, userId: String) = changing("takeOutOfClub $clubId $userId") {
        if (userId == ME) clubs = clubs.filter { it.id != clubId } else changesClub(clubId) { club -> club.copy(members = club.members.filter { it.userId != userId }) }
    }

    override suspend fun deleteClub(clubId: String) = changing("deleteClub $clubId") {
        clubs = clubs.filter { it.id != clubId }
        clubPages = clubPages - clubId
    }

    override suspend fun reportClub(clubId: String, reason: ReportReason, details: String?) = ask("reportClub $clubId ${reason.key} $details")

    override suspend fun openReports(clubId: String): Int {
        ask("openReports $clubId")
        return clubReports[clubId].orEmpty().count { it.status == ReportStatus.Open }
    }

    override suspend fun clubReports(clubId: String): List<ClubReport> {
        ask("clubReports $clubId")
        return clubReports[clubId].orEmpty()
    }

    override suspend fun closeReport(clubId: String, id: String, status: ReportStatus) = changing("closeReport $clubId $id ${status.name}") { reported { if (it.id == id) it.copy(status = status) else it } }

    private fun reported(change: (ClubReport) -> ClubReport) {
        clubReports = clubReports.mapValues { (_, all) -> all.map(change) }
    }

    override suspend fun hideComment(id: String) = changing("hideComment $id") { hides(id) }
    override suspend fun hideMessage(id: String) = changing("hideMessage $id") { hides(id) }
    private fun hides(id: String) {
        reported { if (it.what?.id == id) it.copy(what = it.what?.copy(hidden = true)) else it }
        if (talks.values.any { talk -> talk.comments.any { it.id == id } }) says(id, { admins(it) }) { it.copy(hiddenAt = LATELY) }
    }

    /** Everything said about clubs' books, by the club book's id, also what's further on than you are. */
    var talks = mapOf<String, Talk>()
    var lastHere = LastHere()
    var clubTimes = mapOf<String, List<FinishTime>>()

    /** New to you, by the club book's id. */
    var fresh = mapOf<String, Int>()

    private fun inClub(talk: Talk) = clubs.any { it.id == talk.clubId } && (clubPages[talk.clubId]?.let { club -> (club.books + club.finished).any { it.id == talk.clubBookId } } ?: true)
    private fun admins(talk: Talk) = clubs.any { it.id == talk.clubId && it.role.isAdmin }

    /** As the database does: what's past your place waits, yours never does, and what an admin hid only they and its writer see. */
    override suspend fun discussion(clubBookId: String): Talk? {
        ask("discussion $clubBookId")
        val talk = talks[clubBookId]?.takeIf(::inClub) ?: return null
        val yours = books.find { it.bookId == talk.book.id }
        val reached = if (yours == null) 0.0 else Discussion.reached(yours.percent, yours.status, yours.spoilerShield)
        val open = talk.comments.filter { it.authorId !in blockedIds && (it.hiddenAt == null || it.authorId == ME || admins(talk)) }
        val (ahead, here) = open.partition { it.anchor > reached && it.authorId != ME }
        val waits = ahead.filter { it.deletedAt == null }
        val about = talk.passages.filter { passage -> passage.anchor <= reached || here.any { it.passageId == passage.id } }
        return talk.copy(comments = here, passages = about, locked = waits.size, nextLocked = waits.minOfOrNull { it.anchor }, reached = reached).also { after("discussion $clubBookId") }
    }

    override suspend fun visitDiscussion(clubBookId: String): LastHere {
        ask("visitDiscussion $clubBookId")
        fresh = fresh - clubBookId
        clubCards = clubCards.mapValues { (_, card) -> if (card.clubBookId == clubBookId) card.copy(newComments = 0) else card }
        return lastHere
    }

    override suspend fun clubFinishTimes(clubBookId: String): List<FinishTime> {
        ask("clubFinishTimes $clubBookId")
        return clubTimes[clubBookId].orEmpty()
    }

    private fun talksOn(clubBookId: String, change: (Talk) -> Talk) {
        talks = talks + (clubBookId to change(talks[clubBookId]?.takeIf(::inClub) ?: throw BackendError(403, ClubCareBackend.NOT_YOURS, "no", forReader = Discussion.postProblem(ClubCareBackend.NOT_YOURS))))
    }

    private fun Talk.with(said: NewComment) = copy(comments = comments + Comment(
        "said-${comments.size + 1}", said.parentId, said.passageId, ME, said.words, maxOf(said.anchor, comments.find { it.id == said.parentId }?.anchor ?: 0.0), said.label, LATELY,
        author = Comment.Author("sam", "Sam"),
    ))

    override suspend fun comment(clubBookId: String, said: NewComment) = changing("comment $clubBookId ${said.anchor} ${said.label} to ${said.parentId} under ${said.passageId}: ${said.words}") { talksOn(clubBookId) { it.with(said) } }

    override suspend fun markPassage(clubBookId: String, spot: Spot, words: String) = changing("markPassage $clubBookId ${spot.kind.key} ${spot.from} ${spot.to} ${spot.label}: $words") {
        talksOn(clubBookId) { talk ->
            val there = talk.passages.find { it.kind == spot.kind.key && it.from == spot.from && it.anchor == spot.to }
            val passage = there ?: Passage("marked-${talk.passages.size + 1}", spot.kind.key, null, spot.label, spot.from, spot.to, LATELY)
            (if (there == null) talk.copy(passages = talk.passages + passage) else talk).with(NewComment(words, spot.to, spot.label, passageId = passage.id))
        }
    }

    override suspend fun yourComments(clubBookId: String): Map<String, String> {
        ask("yourComments $clubBookId")
        return talks[clubBookId]?.comments.orEmpty().filter { it.authorId == ME }.associate { it.id to it.body }
    }

    /** Changes one comment, if it's theirs who [may]. */
    private fun says(id: String, may: (Talk) -> Boolean, change: (Comment) -> Comment) {
        val talk = talks.values.find { talk -> talk.comments.any { it.id == id } }?.takeIf { inClub(it) && may(it) } ?: throw yours
        talks = talks + (talk.clubBookId to talk.copy(comments = talk.comments.map { if (it.id == id) change(it) else it }))
    }

    private fun mine(id: String): (Talk) -> Boolean = { talk -> talk.comments.any { it.id == id && it.authorId == ME && it.deletedAt == null } }

    override suspend fun editComment(id: String, words: String) = changing("editComment $id $words") { says(id, mine(id)) { it.copy(body = words, editedAt = LATELY) } }
    override suspend fun deleteComment(id: String) = changing("deleteComment $id") { says(id, mine(id)) { it.copy(body = "", deletedAt = LATELY) } }
    override suspend fun showComment(id: String) = changing("showComment $id") { says(id, ::admins) { it.copy(hiddenAt = null) } }

    override suspend fun react(commentId: String, kind: String, on: Boolean) = changing("react $commentId $kind $on") {
        says(commentId, { true }) { comment -> comment.copy(reactions = comment.reactions.filter { it != Given(kind, ME) } + listOfNotNull(Given(kind, ME).takeIf { on })) }
    }

    override suspend fun reactToPassage(passageId: String, kind: String, on: Boolean) = changing("reactToPassage $passageId $kind $on") {
        talks = talks.mapValues { (_, talk) -> talk.copy(passages = talk.passages.map { if (it.id == passageId) it.reacting(kind, on) else it }) }
    }

    override suspend fun reportComment(id: String, reason: ReportReason, details: String?) = ask("reportComment $id ${reason.key} $details")

    /** All clubs' meetings. The database's clock says [itIs]. */
    var meetings = listOf<Meeting>()
    var itIs: Instant = Instant.parse(LATELY.replace("+00:00", "Z"))

    private fun Meeting.start() = MeetingTimes.moment(at)!!
    private fun meetsIn(clubId: String) = meetings.filter { it.clubId == clubId && clubs.any { club -> club.id == clubId } }.sortedBy { it.start() }
    private fun Meeting.isOver() = start() < itIs.minus(Duration.ofHours(6))

    override suspend fun comingMeetings(clubId: String): List<Meeting> {
        ask("comingMeetings $clubId")
        return meetsIn(clubId).filterNot { it.isOver() }.also { after("comingMeetings $clubId") }
    }

    override suspend fun pastMeetings(clubId: String): List<Meeting> {
        ask("pastMeetings $clubId")
        return meetsIn(clubId).filter { it.isOver() }.reversed()
    }

    override suspend fun meeting(id: String): Meeting? {
        ask("meeting $id")
        return meetings.find { meeting -> meeting.id == id && clubs.any { it.id == meeting.clubId } }
    }

    override suspend fun meetingsAbout(clubBookIds: List<String>): List<BookMeeting> {
        ask("meetingsAbout ${clubBookIds.joinToString()}")
        return meetings.filter { it.clubBookId in clubBookIds && it.start() > itIs }.sortedBy { it.start() }.map { BookMeeting(it.id, it.clubBookId!!, it.at) }
    }

    override suspend fun answerMeeting(id: String, coming: Coming?) = changing("answerMeeting $id ${coming?.name}") {
        if (meetings.none { meeting -> meeting.id == id && clubs.any { it.id == meeting.clubId } }) throw yours
        meetings = meetings.map { meeting -> if (meeting.id == id) meeting.copy(rsvps = meeting.rsvps.filter { it.userId != ME } + listOfNotNull(coming?.let { Rsvp(ME, it, Person(ME, "sam", "Sam")) })) else meeting }
    }

    /** What isn't an admin's the database turns down, and the clubs' cards say when the next one is. */
    private fun plans(clubId: String, change: () -> Unit) {
        if (clubs.none { it.id == clubId && it.role.isAdmin }) throw yours
        change()
        val next = meetsIn(clubId).firstOrNull { it.start() > itIs }
        clubCards[clubId]?.let { card -> clubCards = clubCards + (clubId to card.copy(meeting = next?.let { NextMeeting(it.id, it.at, it.zone) })) }
    }

    private fun Meeting.by(plan: MeetingPlan) = copy(
        title = plan.title, at = "${plan.at}".replace("Z", "+00:00"), ends = "${plan.ends}".replace("Z", "+00:00"), zone = plan.zone, place = plan.place, video = plan.video, notes = plan.notes, clubBookId = plan.clubBookId,
        book = plan.clubBookId?.let { id -> clubPages[clubId]?.let { club -> (club.books + club.finished).find { it.id == id } }?.book?.let { SpaceBook(it.id, it.title) } },
    )

    override suspend fun scheduleMeeting(clubId: String, plan: MeetingPlan) = changing("scheduleMeeting $clubId $plan") { plans(clubId) { meetings = meetings + Meeting("planned-${meetings.size + 1}", clubId, "", "", zone = "").by(plan) } }

    private fun there(clubId: String, id: String) = meetings.find { it.id == id && it.clubId == clubId } ?: throw yours

    override suspend fun changeMeeting(clubId: String, id: String, plan: MeetingPlan) = changing("changeMeeting $clubId $id $plan") { plans(clubId) { there(clubId, id).let { meetings = meetings - it + it.by(plan) } } }
    override suspend fun callOffMeeting(clubId: String, id: String) = changing("callOffMeeting $clubId $id") { plans(clubId) { meetings = meetings - there(clubId, id) } }
    override suspend fun reportMeeting(id: String, reason: ReportReason, details: String?) = ask("reportMeeting $id ${reason.key} $details")

    /** Every club's polls, the latest first. The database's clock says [itIs]. */
    var polls = mapOf<String, List<Poll>>()

    private fun pollsIn(clubId: String) = if (clubs.any { it.id == clubId }) polls[clubId].orEmpty() else emptyList()
    private val closed = BackendError(403, ClubCareBackend.NOT_YOURS, "this poll is closed")

    /** Changes the poll [which] means, when it may be: a club you aren't in has none for you. */
    private fun polled(which: (Poll) -> Boolean, no: BackendError, may: (Poll, ClubRole) -> Boolean, change: (Poll) -> Poll?) {
        val (clubId, poll) = polls.firstNotNullOfOrNull { (club, all) -> all.find(which)?.let { club to it } } ?: throw no
        val role = clubs.find { it.id == clubId }?.role ?: throw yours
        if (!may(poll, role)) throw closed
        polls = polls + (clubId to polls.getValue(clubId).mapNotNull { if (it.id == poll.id) change(it) else it })
    }

    private val gone = BackendError(409, PollsBackend.NO_SUCH_OPTION, "unknown option")
    private fun Poll.without(which: (PollVote) -> Boolean) = copy(votes = votes.filterNot { it.userId == ME && which(it) }).also { if (it == this) throw yours }

    override suspend fun polls(clubId: String): List<Poll> {
        ask("polls $clubId")
        return pollsIn(clubId).also { after("polls $clubId") }
    }

    override suspend fun openPolls(clubId: String): Int {
        ask("openPolls $clubId")
        return pollsIn(clubId).count { it.isOpen(itIs) }
    }

    override suspend fun createPoll(clubId: String, question: String, options: List<String>, many: Boolean) = changing("createPoll $clubId $question $options $many") {
        if (clubs.none { it.id == clubId }) throw yours
        val id = "poll-${polls.values.sumOf { it.size } + 1}"
        polls = polls + (clubId to listOf(Poll(id, question, many, options.mapIndexed { at, label -> PollOption("$id-$at", label) }, by = Person(ME, "sam", "Sam"), byId = ME)) + polls[clubId].orEmpty())
    }

    override suspend fun pickOne(pollId: String, optionId: String?) = changing("pickOne $pollId $optionId") {
        polled({ it.id == pollId }, if (optionId == null) yours else gone, { poll, _ -> poll.isOpen(itIs) }) { poll ->
            if (optionId == null) poll.without { true } else poll.copy(votes = poll.votes.filter { it.userId != ME } + PollVote(optionId, ME))
        }
    }

    override suspend fun pickAny(optionId: String, on: Boolean) = changing("pickAny $optionId $on") {
        polled({ poll -> poll.options.any { it.id == optionId } }, if (on) gone else yours, { poll, _ -> poll.isOpen(itIs) }) { poll ->
            if (on) poll.copy(votes = poll.votes - PollVote(optionId, ME) + PollVote(optionId, ME)) else poll.without { it.optionId == optionId }
        }
    }

    override suspend fun closePoll(id: String) = changing("closePoll $id") { polled({ it.id == id }, yours, { poll, role -> poll.byId == ME || role.isAdmin }) { it.copy(closedAt = LATELY) } }
    override suspend fun deletePoll(id: String) = changing("deletePoll $id") { polled({ it.id == id }, yours, { poll, role -> poll.byId == ME || role.isAdmin }) { null } }

    /** The lists brought to each club, what they have in common, and what the website makes of them. */
    var brought = mapOf<String, List<BroughtList>>()
    var wishes = mapOf<String, List<Wish>>()
    var othersWishes = OthersWishes()

    override suspend fun broughtLists(clubId: String): List<BroughtList> {
        ask("broughtLists $clubId")
        return brought[clubId].orEmpty().also { after("broughtLists $clubId") }
    }

    override suspend fun wishesInCommon(clubId: String): List<Wish> {
        ask("wishesInCommon $clubId")
        return wishes[clubId].orEmpty().also { after("wishesInCommon $clubId") }
    }

    override suspend fun othersWishes(clubId: String): OthersWishes {
        ask("othersWishes $clubId")
        return othersWishes
    }

    private fun brings(clubId: String, list: BroughtList?) {
        if (clubs.none { it.id == clubId }) throw yours
        brought = brought + (clubId to brought[clubId].orEmpty().filter { it.userId != ME } + listOfNotNull(list))
    }

    override suspend fun bringList(clubId: String, collectionId: String?) = changing("bringList $clubId $collectionId") { brings(clubId, BroughtList(ME, collectionId)) }
    override suspend fun stopBringing(clubId: String) = changing("stopBringing $clubId") { brings(clubId, null) }
    override suspend fun putOnClubWishlist(clubId: String, bookId: String) = changing("putOnClubWishlist $clubId $bookId") {}

    /** Every club's goals, by its id, and its quests. The moment they're about is [itIs]. */
    var goals = mapOf<String, List<GoalRow>>()
    var quests = mapOf<String, List<Quest>>()

    override suspend fun clubGoal(clubId: String, year: Int?): GoalRow? {
        ask("clubGoal $clubId ${year ?: "now"}")
        val role = clubs.find { it.id == clubId }?.role
        val set = goals[clubId].orEmpty().filter { it.goal != null }
        val thisYear = ClubGoal.year(itIs)
        val which = year ?: ClubGoal.nextYear(itIs)?.takeIf { set.none { one -> one.year == thisYear } } ?: thisYear
        return (if (role == null) null else (set.find { it.year == which } ?: GoalRow(which, mine = 0)).copy(canEdit = role.isAdmin)).also { after("clubGoal $clubId ${year ?: "now"}") }
    }

    override suspend fun setClubGoal(clubId: String, year: Int, kind: ClubGoal.Kind, target: Int?) = changing("setClubGoal $clubId $year ${kind.key} $target") {
        if (clubs.find { it.id == clubId }?.role?.isAdmin != true) throw yours
        val was = goals[clubId].orEmpty().find { it.year == year }
        // Another kind counts from nothing here. The database counts it anew.
        val now = target?.let { (was ?: GoalRow(year, members = 4, mine = 0)).copy(goal = ClubGoal.Goal(kind, it, was?.goal?.takeIf { old -> old.kind == kind }?.progress ?: 0, year)) }
        goals = goals + (clubId to goals[clubId].orEmpty().filter { it.year != year } + listOfNotNull(now))
    }

    override suspend fun clubQuests(clubId: String): List<Quest> {
        ask("clubQuests $clubId")
        return if (clubs.any { it.id == clubId }) quests[clubId].orEmpty() else emptyList()
    }

    /** Recommendations and notes that came to you, those still ahead, and the ones you sent. What you put away is left out of the first. */
    var notesToYou = listOf<FriendNote>()
    var notesAhead = listOf<WaitingNote>()
    var notesByYou = listOf<FriendNote>()

    private fun noteRefused(code: String, why: String) = BackendError(if (code == FriendNotesBackend.SENT_ALREADY) 409 else 400, code, "The note wasn't taken", forReader = FriendNotes.says(why))

    private fun cameToYou() = notesToYou.filter { it.author?.id !in blockedIds }

    private fun ahead(bookId: String?) = notesAhead.filter { it.author.id !in blockedIds && (bookId == null || it.book.id == bookId) }

    override suspend fun notesForYou(since: Instant): NotesForYou {
        ask("notesForYou")
        return NotesForYou(
            cameToYou().filter { it.kind == NoteKind.Recommend && !it.added },
            cameToYou().filter { note -> note.reachedAt?.let { Days.instant(it) >= since } == true }.sortedByDescending { it.reachedAt }, ahead(null),
        ).also { after("notesForYou") }
    }

    private fun byYou(bookId: String) = notesByYou.filter { it.book?.id == bookId && it.recipient?.id !in blockedIds }

    override suspend fun bookNotes(bookId: String): BookNotes {
        ask("bookNotes $bookId")
        return BookNotes(cameToYou().filter { it.book?.id == bookId }, byYou(bookId), ahead(bookId)).also { after("bookNotes $bookId") }
    }

    override suspend fun sentNotes(bookId: String): List<FriendNote> {
        ask("sentNotes $bookId")
        return byYou(bookId).also { after("sentNotes $bookId") }
    }

    override suspend fun sendFriendNote(to: String, bookId: String, kind: NoteKind, percent: Int?, words: String?) = changing("sendFriendNote $to $bookId $kind $percent '${words.orEmpty()}'") {
        val together = buddyReads.any { read -> read.book.id == bookId && read.joined && read.members.any { it.joined && it.person.id == to } }
        if (to !in friendIds && !together || to in blockedIds) throw noteRefused("42501", "row-level security")
        if (kind == NoteKind.Recommend && byYou(bookId).any { it.kind == kind && it.recipient?.id == to }) throw noteRefused(FriendNotesBackend.SENT_ALREADY, "friend_notes_one_recommendation")
        val book = books.find { it.bookId == bookId }?.book?.let { SpaceBook(bookId, it.title, it.authors, it.coverUrl) } ?: SpaceBook(bookId, bookId)
        notesByYou = listOf(FriendNote("sent-${notesByYou.size + 1}", kind, percent?.toDouble(), words?.trim()?.ifEmpty { null }, "$itIs", author = you, recipient = somebody(to), book = book)) + notesByYou
    }

    override suspend fun deleteFriendNote(id: String) = changing("deleteFriendNote $id") {
        if ((notesToYou + notesByYou).none { it.id == id }) throw BackendError(404, BackendError.GONE, "No such note")
        notesToYou = notesToYou.filter { it.id != id }
        notesByYou = notesByYou.filter { it.id != id }
    }

    override suspend fun dismissRecommendation(id: String) = changing("dismissRecommendation $id") { notesToYou = notesToYou.filter { it.id != id } }

    override suspend fun reportFriendNote(id: String, reason: ReportReason, details: String?) = ask("reportFriendNote $id ${reason.key} $details")

    /** Shelves with a page: friends' with all their books, and of yours what the page has besides its books. */
    var shelfPages = listOf<SharedShelf>()

    /** What the database says against the next thing you do with one, by its name. */
    var refusesShelves: String? = null

    private fun pageBecomes(id: String, to: (SharedShelf) -> SharedShelf) {
        val blank = mine.find { it.id == id }?.let { own -> SharedShelf(id, own.name, owner = you, viewer = ShelfViewer.Owner, count = 0) }
        shelfPages = (if (shelfPages.none { it.id == id }) shelfPages + listOfNotNull(blank) else shelfPages).map { if (it.id == id) to(it) else it }
    }

    private fun ShelfRow.space() = SpaceBook(book.id, book.title, book.authors, book.coverUrl)

    /** The way the database answers it: what you have and have read, and nothing of anybody blocked. */
    private fun shown(id: String): SharedShelf? {
        val kept = shelfPages.find { it.id == id }
        val yours = mine.find { it.id == id }
        val page = when {
            yours != null -> {
                val rows = yours.books.mapNotNull { copy -> books.find { it.id == copy } }
                val entries = rows.map { row -> kept?.books?.find { it.copyId == row.id }?.copy(book = row.space()) ?: SharedShelf.Entry(row.id, row.space()) }
                (kept ?: SharedShelf(id, yours.name, owner = you, viewer = ShelfViewer.Owner, count = 0)).copy(
                    name = yours.name, description = yours.description, numbered = yours.numbered, audience = ShelfAudience.of(yours.audience), books = entries, count = entries.size, canAnswer = true,
                    copies = kept?.copies ?: SharedShelf.Copies(0, null),
                )
            }
            kept == null || kept.owner.id == ME || kept.owner.id in blockedIds || kept.audience == ShelfAudience.Private -> return null
            else -> {
                val entries = kept.books.map { on -> on.copy(mine = books.find { it.bookId == on.book.id }?.let { SharedShelf.Mine(it.status, it.percent) }) }
                kept.copy(books = entries, count = entries.size, myRead = entries.count { it.mine?.status == "finished" }, missing = entries.count { it.mine == null })
            }
        }
        val social = page.copy(replyCount = page.replies.size, lastReply = page.replies.lastOrNull()?.let { SharedShelf.Last(it.author.id, it.author.displayName, it.body, it.at) })
        return social.without(blockedIds.toSet())
    }

    override suspend fun sharedShelf(id: String): SharedShelf? {
        ask("sharedShelf $id")
        return shown(id).also { after("sharedShelf $id") }
    }

    override suspend fun shelfFeed(userIds: List<String>): List<SharedShelf> {
        ask("shelfFeed")
        return shelfPages.filter { it.owner.id in userIds && it.sharedAt != null }.mapNotNull { shown(it.id)?.row() }.sortedByDescending { it.sharedAt }.also { after("shelfFeed") }
    }

    private fun shelfRefused(why: String, says: (String?) -> String) = BackendError(if (why == "shelf not found") 403 else 400, if (why == "shelf not found") "42501" else "P0001", why, forReader = says(why))

    override suspend fun shareShelf(id: String) = changing("shareShelf $id") {
        val shelf = mine.find { it.id == id } ?: throw BackendError(404, BackendError.GONE, "No such shelf")
        val why = refusesShelves ?: if (shelf.audience == "private") "shelf_private" else if (shelf.books.none { it !in private }) "shelf_empty" else null
        if (why != null) throw shelfRefused(why, SharedShelves::shareError)
        pageBecomes(id) { it.copy(sharedAt = it.sharedAt ?: "$itIs") }
    }

    override suspend fun noteOnShelf(id: String, copyId: String, note: String?) = changing("noteOnShelf $id $copyId ${note?.let { "'$it'" }}") {
        if (mine.find { it.id == id }?.books?.contains(copyId) != true) throw BackendError(404, BackendError.GONE, "Not on it")
        pageBecomes(id) { page ->
            val had = page.books.find { it.copyId == copyId } ?: SharedShelf.Entry(copyId, books.first { it.id == copyId }.space())
            page.copy(books = page.books.filter { it.copyId != copyId } + had.copy(note = note))
        }
    }

    override suspend fun answerShelf(id: String, words: String) = changing("answerShelf $id $words") {
        val why = refusesShelves ?: if (shown(id)?.canAnswer != true) "shelf not found" else null
        if (why != null) throw shelfRefused(why, SharedShelves::replyError)
        pageBecomes(id) { it.copy(replies = it.replies + SharedShelf.Said("said-${it.replies.size + 1}", you, words.trim(), "$itIs")) }
    }

    override suspend fun removeShelfReply(id: String) = changing("removeShelfReply $id") {
        if (shelfPages.none { page -> page.replies.any { it.id == id } }) throw BackendError(404, BackendError.GONE, "No such reply of yours")
        shelfPages = shelfPages.map { page -> page.copy(replies = page.replies.filter { it.id != id }) }
    }

    override suspend fun suggestForShelf(id: String, bookId: String, note: String?) = changing("suggestForShelf $id $bookId ${note?.let { "'$it'" }}") {
        val page = shown(id)
        val why = refusesShelves ?: when {
            page?.canAnswer != true -> "shelf not found"
            page.books.any { it.book.id == bookId } -> "shelf_suggestion_on_shelf"
            page.suggestions.any { it.book.id == bookId } -> SharedShelves.SUGGESTED_ALREADY
            else -> null
        }
        if (why != null) throw BackendError(400, "P0001", why)
        val book = books.find { it.bookId == bookId }?.space() ?: SpaceBook(bookId, catalog[bookId]?.title ?: bookId, catalog[bookId]?.authors.orEmpty())
        pageBecomes(id) { it.copy(suggestions = it.suggestions + SharedShelf.Suggested("asked-$bookId", you, book, note, "$itIs")) }
    }

    private fun suggestion(id: String) = shelfPages.firstNotNullOfOrNull { page -> page.suggestions.find { it.id == id }?.let { page to it } } ?: throw BackendError(404, BackendError.GONE, "Answered, or taken back")
    private fun answered(id: String) { shelfPages = shelfPages.map { page -> page.copy(suggestions = page.suggestions.filter { it.id != id }) } }

    override suspend fun takeBackSuggestion(id: String) = changing("takeBackSuggestion $id") {
        suggestion(id)
        answered(id)
    }

    /** A book that's new to you goes on your list first. */
    private fun listed(book: SpaceBook): String = books.find { it.bookId == book.id }?.id ?: "copy-${book.id}".also { copy ->
        books = listOf(ShelfRow(copy, "want_to_read", updatedAt = now, book = ShelfRow.Book(book.id, book.title, book.authors, book.coverUrl))) + books
    }

    override suspend fun decideSuggestion(id: String, add: Boolean) = changing("decideSuggestion $id $add") {
        val (page, asked) = suggestion(id)
        answered(id)
        if (!add) return@changing
        val copy = listed(asked.book)
        shelf(page.id) { if (copy in it.books) it else it.copy(books = it.books + copy) }
        pageBecomes(page.id) { it.copy(books = it.books + SharedShelf.Entry(copy, asked.book, asked.note, asked.from)) }
    }

    override suspend fun addShelfToList(id: String): Int {
        ask("addShelfToList $id")
        val missing = shown(id)?.books.orEmpty().filter { it.mine == null }
        missing.forEach { listed(it.book) }
        after("addShelfToList")
        return missing.size
    }

    override suspend fun copyShelf(id: String): String {
        ask("copyShelf $id")
        val page = shown(id)?.takeIf { it.viewer != ShelfViewer.Owner }
        (refusesShelves ?: if (page == null) "shelf not found" else null)?.let { throw shelfRefused(it, SharedShelves::copyError) }
        val copies = page!!.books.map { listed(it.book) }
        val name = (listOf(page.name, "${page.name} (copy)") + (2..30).map { "${page.name} (copy $it)" }).first { name -> mine.none { it.name.equals(name, ignoreCase = true) } }
        val made = "copy-of-$id-${mine.size}"
        mine += MyShelf(made, name, page.description, copies, numbered = page.numbered)
        pageBecomes(made) { it.copy(copiedFrom = SharedShelf.CopiedFrom(page.owner, id, page.name)) }
        after("copyShelf")
        return made
    }

    override suspend fun reportShelf(id: String, reason: ReportReason, details: String?) = ask("reportShelf $id ${reason.key} $details")
    override suspend fun reportShelfReply(id: String, reason: ReportReason, details: String?) = ask("reportShelfReply $id ${reason.key} $details")

    /** What you lend and borrow, what friends would lend, and what's free to send. It refuses as the database does. */
    var lending = listOf<MyCopy>()
    var borrowing = listOf<Borrowing>()
    var friendsLend = listOf<FriendCopy>()
    var freeToSend = listOf<FreeToSend>()

    /** Whom you told not now, by their request, with its copy. */
    private val notNow = mutableMapOf<String, Pair<String, LoanRequest>>()

    private fun loanRefused(why: String, hint: String?, code: String = "P0001") = BackendError(if (code == "P0001") 400 else 403, code, why, forReader = Lending.says(why, hint))
    private fun lendingBecomes(copyId: String, to: (MyCopy) -> MyCopy?) { lending = lending.mapNotNull { if (it.copyId == copyId) to(it) else it } }
    private fun friendsCopyBecomes(copyId: String, to: (FriendCopy) -> FriendCopy) { friendsLend = friendsLend.map { if (it.copyId == copyId) to(it) else it } }
    private fun asksFor(requestId: String): Pair<MyCopy, LoanRequest> = lending.firstNotNullOfOrNull { copy -> copy.waiting.find { it.id == requestId }?.let { copy to it } } ?: throw loanRefused("loan_no_request", "That request is no longer open.")

    override suspend fun myLending(): List<MyCopy> {
        ask("myLending")
        return lending.map { copy ->
            copy.copy(loan = copy.loan?.let { if (it.person?.id in blockedIds) it.copy(person = null, percent = null) else it }, waiting = copy.waiting.filter { it.person?.id !in blockedIds })
        }.also { after("myLending") }
    }

    override suspend fun myBorrowing(): List<Borrowing> {
        ask("myBorrowing")
        return borrowing.filter { it.owner?.id !in blockedIds }.also { after("myBorrowing") }
    }

    override suspend fun friendsLending(bookId: String?): List<FriendCopy> {
        ask("friendsLending $bookId")
        return friendsLend.filter { it.owner.id !in blockedIds && (bookId == null || it.book.id == bookId) }.also { after("friendsLending") }
    }

    override suspend fun freeToShare(): List<FreeToSend> {
        ask("freeToShare")
        return freeToSend.also { after("freeToShare") }
    }

    override suspend fun setLending(copyId: String, on: Boolean, remindDays: Int?, note: String?) = changing("setLending $copyId $on $remindDays '${note.orEmpty()}'") {
        val row = books.find { it.id == copyId } ?: throw loanRefused("loan_not_yours", null, "42501")
        val now = lending.find { it.copyId == copyId }
        when {
            on && copyId in private -> throw loanRefused("loan_private", "A private book can't be lent. Turn off Private first.")
            on && now == null -> lending += MyCopy(copyId, SpaceBook(row.bookId, row.book.title, row.book.authors, row.book.coverUrl), true, remindDays, note?.trim()?.ifEmpty { null })
            on -> lendingBecomes(copyId) { it.copy(on = true, remindDays = remindDays, note = note?.trim()?.ifEmpty { null }) }
            else -> lendingBecomes(copyId) { if (it.loan == null) null else it.copy(on = false, remindDays = null, note = null, kept = false, waiting = emptyList()) }
        }
    }

    override suspend fun readyToLend(copyId: String) = changing("readyToLend $copyId") { lendingBecomes(copyId) { it.copy(kept = false) } }

    override suspend fun answerLoan(requestId: String, lend: Boolean) = changing("answerLoan $requestId $lend") {
        val (copy, request) = asksFor(requestId)
        if (lend && copy.loan != null) throw loanRefused("loan_out", "Someone has it now. Mark it as back first.")
        if (!lend) notNow[requestId] = copy.copyId to request
        lendingBecomes(copy.copyId) {
            it.copy(waiting = it.waiting - request, kept = it.kept && !lend, loan = if (lend) Loan(requestId, request.person, it.remindDays?.let { days -> Days.addDays(loanDay, days) }, false, null) else it.loan)
        }
    }

    private val loanDay get() = Days.dayKey("$itIs", "UTC")

    override suspend fun undoNotNow(requestId: String) = changing("undoNotNow $requestId") {
        val (copyId, request) = notNow.remove(requestId) ?: throw loanRefused("loan_no_request", "That request is no longer open.")
        lendingBecomes(copyId) { it.copy(waiting = listOf(request) + it.waiting) }
    }

    override suspend fun askForBack(loanId: String, note: String?) = changing("askForBack $loanId '${note.orEmpty()}'") {
        val copy = lending.find { it.loan?.id == loanId && it.loan?.askedBack == false } ?: throw loanRefused("loan_not_out", "You've already asked, or it's back.")
        lendingBecomes(copy.copyId) { it.copy(kept = it.on, loan = it.loan?.copy(askedBack = true)) }
    }

    override suspend fun returnLoan(loanId: String) = changing("returnLoan $loanId") {
        val yours = lending.find { it.loan?.id == loanId }
        val held = borrowing.find { it.id == loanId && it.lent }
        if (yours == null && held == null) throw loanRefused("loan_not_out", "That one is already back.")
        if (yours != null) lendingBecomes(yours.copyId) { if (it.on) it.copy(loan = null) else null }
        if (held != null) {
            borrowing -= held
            friendsCopyBecomes(held.copyId) { it.copy(state = if (held.askedBack) CopyState.Kept else CopyState.Home, withMe = false, dueOn = null, holder = null, percent = null) }
        }
    }

    override suspend fun keepLonger(loanId: String) = changing("keepLonger $loanId") {
        val loan = borrowing.find { it.id == loanId && Lending.moreTime(it, loanDay) } ?: throw loanRefused("loan_no_more_time", "You can ask for more time in the last week, unless its owner needs it back.")
        val due = Days.addDays(maxOf(loan.dueOn.orEmpty(), loanDay), 14)
        borrowing = borrowing.map { if (it.id == loanId) it.copy(dueOn = due) else it }
        friendsCopyBecomes(loan.copyId) { it.copy(dueOn = due) }
    }

    override suspend fun askToBorrow(copyId: String, message: String?): String {
        val id = "asked-$copyId"
        changing("askToBorrow $copyId '${message.orEmpty()}'") {
            val copy = friendsLend.find { it.copyId == copyId && it.owner.id in friendIds && it.owner.id !in blockedIds } ?: throw loanRefused("loan_not_lending", "That book isn't on the lending shelf any more.", "42501")
            if (copy.myRequest != null || copy.withMe) throw loanRefused("loan_already_asked", "You've already asked for this one.")
            if (copy.notNow) throw loanRefused("loan_not_now", "They said not right now. Try again in a couple of weeks.")
            friendsCopyBecomes(copyId) { it.copy(myRequest = id, waiting = it.waiting + Waiter(you, true, "$itIs")) }
            borrowing += Borrowing(id, false, copyId, copy.owner, copy.book)
        }
        return id
    }

    override suspend fun cancelLoan(requestId: String) = changing("cancelLoan $requestId") {
        borrowing = borrowing.filter { it.id != requestId || it.lent }
        friendsLend = friendsLend.map { copy -> if (copy.myRequest == requestId) copy.copy(myRequest = null, waiting = copy.waiting.filter { !it.me }) else copy }
    }

    /** Those you're in or invited to, with everything that's true of them: what you don't get to see of it is left out when you ask. */
    var buddyReads = listOf<BuddyRead>()

    /** Who a host took out of one, by its id. */
    var takenOut = mapOf<String, Set<String>>()
    var pagesOfBooks = mapOf<String, Int>()

    private fun buddyRefused(why: String, code: String = "P0001") = BackendError(if (code == "P0001") 400 else 403, code, why, forReader = FriendNotes.says(why))

    private fun openTo(read: BuddyRead): BuddyRead {
        val seen = read.members.filter { it.person.id !in blockedIds }
        val finished = (seen.find { it.person.id == ME }?.percent ?: 0.0) >= 100
        return read.copy(members = seen.map { it.copy(percent = it.percent.takeIf { _ -> read.joined && it.joined }, rating = it.rating.takeIf { _ -> finished || it.person.id == ME }) }
            .sortedWith(compareByDescending<BuddyMember> { it.person.id == ME }.thenByDescending { it.joined }))
    }

    private fun buddyReadOf(id: String) = buddyReads.find { it.id == id }
    private fun hostedRead(id: String) = buddyReadOf(id)?.takeIf { it.hosting } ?: throw buddyRefused("not_host", "42501")
    private fun readBecomes(read: BuddyRead) { buddyReads = buddyReads.map { if (it.id == read.id) read else it } }

    override suspend fun buddyReads(): List<BuddyRead> {
        ask("buddyReads")
        return buddyReads.filter { !it.ended }.sortedBy { it.joined }.map(::openTo).also { after("buddyReads") }
    }

    override suspend fun buddyRead(id: String): BuddyRead? {
        ask("buddyRead $id")
        return buddyReadOf(id)?.let(::openTo).also { after("buddyRead $id") }
    }

    private fun checkDays(starts: String?, ends: String?) {
        if (starts != null && ends != null && Days.daysBetween(starts, ends) !in 0..BuddySchedule.LONGEST_DAYS) throw buddyRefused("buddy_read_dates")
    }

    private fun invited(read: BuddyRead, friends: List<String>): BuddyRead {
        val fresh = friends.distinct().filter { id -> read.members.none { it.person.id == id } && id !in takenOut[read.id].orEmpty() }
        if (friends.any { it !in friendIds || it in blockedIds }) throw buddyRefused("not_friends", "42501")
        if (read.members.size + fresh.size > BuddyReads.MOST) throw buddyRefused("buddy_read_full")
        return read.copy(members = read.members + fresh.map { BuddyMember(somebody(it), false, BuddyRole.Reader, null, false, null) })
    }

    override suspend fun startBuddyRead(bookId: String, friends: List<String>, starts: String?, ends: String?): String {
        val id = "buddy-${buddyReads.size + 1}"
        changing("startBuddyRead $bookId $friends $starts $ends") {
            if (friends.isEmpty()) throw buddyRefused("buddy_read_alone")
            checkDays(starts, ends)
            val copy = books.find { it.bookId == bookId }
            val book = copy?.book?.let { SpaceBook(bookId, it.title, it.authors, it.coverUrl) } ?: SpaceBook(bookId, bookId)
            val you = BuddyMember(you, true, BuddyRole.Host, copy?.percent ?: 0.0, false, null)
            buddyReads = listOf(invited(BuddyRead(id, false, starts, ends, true, BuddyRole.Host, null, book, emptyList(), listOf(you)), friends)) + buddyReads
        }
        return id
    }

    override suspend fun inviteToBuddyRead(id: String, friends: List<String>) = changing("inviteToBuddyRead $id $friends") {
        readBecomes(invited(buddyReadOf(id)?.takeIf { it.joined } ?: throw buddyRefused("not in that buddy read", "42501"), friends))
    }

    override suspend fun answerBuddyRead(id: String, join: Boolean) = changing("answerBuddyRead $id $join") {
        val read = buddyReadOf(id)?.takeIf { !it.joined && !it.ended } ?: throw buddyRefused("no invitation", "42501")
        if (!join) buddyReads -= read
        else readBecomes(read.copy(joined = true, invitedBy = null, members = read.members.map { if (it.person.id == ME) it.copy(joined = true, percent = books.find { copy -> copy.bookId == read.book.id }?.percent ?: 0.0) else it }))
    }

    override suspend fun leaveBuddyRead(id: String) = changing("leaveBuddyRead $id") {
        buddyReads -= buddyReadOf(id)?.takeIf { it.joined } ?: throw buddyRefused("not in that buddy read", "42501")
    }

    override suspend fun setBuddySchedule(id: String, starts: String?, ends: String?, weeks: List<BuddyWeek>) = changing("setBuddySchedule $id $starts $ends ${weeks.map { it.label }}") {
        val read = hostedRead(id)
        checkDays(starts, ends)
        if (weeks.isNotEmpty() && (starts == null || ends == null || weeks.first().starts < starts || weeks.last().ends > ends) || weeks.any { Words.length(it.label.trim()) !in 1..BuddySchedule.LONGEST_LABEL }) throw buddyRefused("buddy_schedule_invalid")
        readBecomes(read.copy(starts = starts, ends = ends, weeks = weeks))
    }

    private fun otherIn(read: BuddyRead, userId: String) = read.members.find { it.person.id == userId && userId != ME && it.role != BuddyRole.Host } ?: throw buddyRefused("not in that buddy read", "42501")

    override suspend fun setBuddyCohost(id: String, userId: String, cohost: Boolean) = changing("setBuddyCohost $id $userId $cohost") {
        val read = hostedRead(id)
        val who = otherIn(read, userId).takeIf { it.joined } ?: throw buddyRefused("not in that buddy read", "42501")
        readBecomes(read.copy(members = read.members.map { if (it == who) it.copy(role = if (cohost) BuddyRole.CoHost else BuddyRole.Reader) else it }))
    }

    override suspend fun removeFromBuddyRead(id: String, userId: String) = changing("removeFromBuddyRead $id $userId") {
        val read = hostedRead(id)
        readBecomes(read.copy(members = read.members - otherIn(read, userId)))
        takenOut += id to takenOut[id].orEmpty() + userId
    }

    override suspend fun bookPages(bookId: String): Int? {
        ask("bookPages $bookId")
        return pagesOfBooks[bookId]
    }

    /** Whether you're in the league, each week of it by how many weeks ago it was, and your duels: who it's against among [people]. */
    var leagueJoined = false
    var leagues = mapOf<Int, List<LeaguePlace>>()
    var duels = listOf<DuelWith>()

    private fun noDuel(why: String) = BackendError(400, LeagueBackend.NOT_THAT, why)

    override suspend fun league(weeksAgo: Int, zone: ZoneId): LeagueBoard {
        ask("league $weeksAgo")
        return LeagueBoard(leagueJoined, if (leagueJoined) leagues[weeksAgo].orEmpty().filter { it.person.id == ME || it.person.id in friendIds } else emptyList()).also { after("league $weeksAgo") }
    }

    override suspend fun setLeagueJoined(joined: Boolean) = changing("joinLeague $joined") { leagueJoined = joined }

    override suspend fun duels(): List<DuelWith> {
        ask("duels")
        return duels.filter { it.other.id !in blockedIds }.also { after("duels") }
    }

    override suspend fun createDuel(opponent: String, metric: DuelMetric, days: Int?, bookId: String?, zone: ZoneId) = changing("createDuel $opponent $metric $days $bookId") {
        if (opponent !in friendIds) throw noDuel("you can only challenge a friend")
        if (duels.any { it.other.id == opponent && it.duel.status != DuelStatus.Finished }) throw noDuel("you already have a duel going with them")
        val book = books.find { it.book.id == bookId }?.book?.let { FriendBook(it.id, it.title, it.authors.firstOrNull()) }
        duels = listOf(DuelWith(Duel("duel-${duels.size + 1}", ME, opponent, metric, bookId, days, DuelStatus.Pending, null, null, null, null), somebody(opponent), book)) + duels
    }

    override suspend fun answerDuel(id: String, accept: Boolean, zone: ZoneId) = changing("answerDuel $id $accept") {
        val asked = duels.find { it.duel.id == id && it.duel.opponentId == ME && it.duel.status == DuelStatus.Pending } ?: throw noDuel("that invitation is no longer open")
        duels = duels.mapNotNull { if (it !== asked) it else if (accept) it.copy(duel = it.duel.copy(status = DuelStatus.Active, endsAt = it.duel.days?.let { days -> "${itIs.plus(Duration.ofDays(days.toLong()))}" }, challengerScore = 0.0, opponentScore = 0.0)) else null }
    }

    override suspend fun cancelDuel(id: String) = changing("cancelDuel $id") {
        val mine = duels.find { it.duel.id == id && (it.duel.status == DuelStatus.Pending && it.duel.challengerId == ME || it.duel.status == DuelStatus.Active && it.duel.metric == DuelMetric.Finish) } ?: throw noDuel("that duel can't be called off")
        duels = duels - mine
    }

    /** Every club's free books, the newest first, whose copies of them show to you, and what the free libraries have. */
    var libraries = mapOf<String, List<LibraryBook>>()
    var clubCopies = listOf<ClubLibrary.Copy>()
    var freeBooks = listOf<FreeBook>()
    var classics = listOf<FreeBook>()

    private fun libraryOf(clubId: String) = if (clubs.any { it.id == clubId }) libraries[clubId].orEmpty() else emptyList()

    override suspend fun clubLibrary(clubId: String): List<LibraryBook> {
        ask("clubLibrary $clubId")
        return libraryOf(clubId).also { after("clubLibrary $clubId") }
    }

    override suspend fun libraryCount(clubId: String): Int {
        ask("libraryCount $clubId")
        return libraryOf(clubId).size
    }

    override suspend fun libraryCopies(bookIds: Collection<String>, userIds: Collection<String>): List<ClubLibrary.Copy> {
        ask("libraryCopies $bookIds $userIds")
        return clubCopies.filter { it.bookId in bookIds && it.userId in userIds }.also { after("libraryCopies $bookIds $userIds") }
    }

    override suspend fun freeBooks(clubId: String, words: String): List<FreeBook> {
        ask("freeBooks $clubId '$words'")
        val there = libraryOf(clubId)
        fun FreeBook.now() = copy(inLibrary = there.any { it.book.title == title })
        return (if (words.trim().length < 2) classics.filter { book -> there.none { it.book.title == book.title } } else freeBooks.filter { words.trim().lowercase() in it.title.lowercase() }).map { it.now() }
            .also { after("freeBooks $clubId '$words'") }
    }

    override suspend fun addToLibrary(clubId: String, book: FreeBook) = changing("addToLibrary $clubId ${book.key}") {
        if (clubs.none { it.id == clubId }) throw BackendError(500, "website", "no", forReader = "That didn't work. Try again in a moment.")
        if (libraryOf(clubId).none { it.book.title == book.title }) {
            val at = SpaceBook(book.bookId ?: "b-new-${libraryOf(clubId).size}", book.title, book.authors, book.coverUrl)
            libraries = libraries + (clubId to listOf(LibraryBook(at, book.publishedYear, "a/b".takeIf { book.ebook }, "1".takeIf { book.audiobook }, ME, "$itIs")) + libraryOf(clubId))
        }
    }

    override suspend fun removeFromLibrary(clubId: String, bookId: String) = changing("removeFromLibrary $clubId $bookId") {
        val one = libraryOf(clubId).find { it.book.id == bookId } ?: throw yours
        if (one.addedBy != ME && !clubs.first { it.id == clubId }.role.isAdmin) throw yours
        libraries = libraries + (clubId to libraryOf(clubId) - one)
    }

    /** Every club's votes on its next book, the latest first, and what it could vote on. Of the others' ballots there's only how many. */
    var votes = mapOf<String, List<RoundDetail>>()
    var votable = mapOf<String, List<Wish>>()

    private fun roundsIn(clubId: String) = if (clubs.any { it.id == clubId }) votes[clubId].orEmpty() else emptyList()

    /** Changes round [id], when it may be. Null takes it away. */
    private fun round(id: String, no: BackendError = yours, may: (ClubRole) -> Boolean = { true }, change: (RoundDetail, clubId: String) -> RoundDetail?) {
        val (clubId, its) = votes.firstNotNullOfOrNull { (club, all) -> all.find { it.round.id == id }?.let { club to it } } ?: throw no
        if (clubs.find { it.id == clubId }?.role?.let(may) != true) throw no
        val now = change(its, clubId)
        votes = votes + (clubId to votes.getValue(clubId).mapNotNull { if (it.round.id == id) now else it })
        val open = votes.getValue(clubId).firstOrNull { it.round.status != VoteStatus.Closed }
        clubCards[clubId]?.let { card -> clubCards = clubCards + (clubId to card.copy(round = open?.let { ClubRound(it.round.status == VoteStatus.Voting, it.nominations.size) })) }
    }

    private fun refused(words: String) = BackendError(403, ClubCareBackend.NOT_YOURS, words)
    private fun odd(words: String) = BackendError(400, BookVote.BOOKS_CHANGED, words)

    override suspend fun rounds(clubId: String): List<VoteRound> {
        ask("rounds $clubId")
        return roundsIn(clubId).map { it.round }.also { after("rounds $clubId") }
    }

    override suspend fun roundDetail(round: VoteRound): RoundDetail {
        ask("roundDetail ${round.id}")
        return votes.values.flatten().find { it.round.id == round.id }?.copy(round = round) ?: RoundDetail(round, emptyList())
    }

    override suspend fun roundTurn(clubId: String): VoteTurn? {
        ask("roundTurn $clubId")
        return roundsIn(clubId).find { it.round.status != VoteStatus.Closed }?.let { its ->
            if (its.round.status == VoteStatus.Voting) VoteTurn(true, its.ballot.isNotEmpty()) else VoteTurn(false, its.nominations.any { it.byId == ME && !it.club })
        }
    }

    override suspend fun lastPick(clubId: String): LastPick? {
        ask("lastPick $clubId")
        return roundsIn(clubId).find { it.round.status == VoteStatus.Closed }?.let { its -> its.round.winner?.let { LastPick(it, its.nominations.size) } }
    }

    override suspend fun openRounds(): List<OpenRound> {
        ask("openRounds")
        return clubs.flatMap { club -> roundsIn(club.id).filter { it.round.status == VoteStatus.Nominating }.map { OpenRound(it.round.id, club.id, club.name, it.round.title) } }
    }

    override suspend fun voteBooks(clubId: String): List<Wish> {
        ask("voteBooks $clubId")
        val there = roundsIn(clubId).filter { it.round.status != VoteStatus.Closed }.flatMap { it.nominations }.mapTo(HashSet()) { it.book.id }
        return votable[clubId].orEmpty().filter { it.book.id !in there }
    }

    private fun put(roundId: String, at: Int, book: SpaceBook, club: Boolean, pitch: String?) = Nomination("$roundId-n$at", book, Person(ME, "sam", "Sam"), ME, club, pitch)

    override suspend fun startRound(clubId: String, title: String, each: Int, books: List<String>) = changing("startRound $clubId '$title' $each $books") {
        if (clubs.none { it.id == clubId && it.role.isAdmin }) throw yours
        if (roundsIn(clubId).any { it.round.status != VoteStatus.Closed }) throw BackendError(409, RoundsBackend.THERE_ALREADY, "a round is open")
        val id = "round-${votes.values.sumOf { it.size } + 1}"
        votes = votes + (clubId to listOf(RoundDetail(VoteRound(id, title.ifEmpty { "January pick" }, VoteStatus.Nominating, each), books.mapIndexed { at, book -> votable.getValue(clubId).first { it.book.id == book }.let { put(id, at, it.book, it.wantedBy.size > 1, null) } })) + votes[clubId].orEmpty())
        round(id) { its, _ -> its }
    }

    /** Your favorite wins, or else the book that came first. */
    override suspend fun advanceRound(id: String, from: VoteStatus) = changing("advanceRound $id ${from.key}") {
        round(id, may = { it.isAdmin }) { its, clubId ->
            if (its.round.status != from) return@round its
            if (from == VoteStatus.Nominating) {
                if (its.nominations.isEmpty()) throw odd("nominate at least one book first")
                return@round its.copy(round = its.round.copy(status = VoteStatus.Voting), votesIn = 0)
            }
            if (its.votesIn == 0 && its.nominations.size > 1) throw odd("nobody has voted yet")
            val order = its.ballot + its.nominations.map { it.id }.filter { it !in its.ballot }
            val won = its.nominations.first { it.id == order.first() }.book
            changesClub(clubId) { club -> club.copy(books = club.books + ClubBook("cb-${won.id}", won, current = club.current == null)) }
            its.copy(
                round = its.round.copy(status = VoteStatus.Closed, winner = won.id, closedAt = "$itIs"), votesIn = 0,
                results = if (its.votesIn == 0) emptyList() else order.mapIndexed { at, one -> RoundResult(one, order.size - at, if (at == 0) 1 else 0, its.votesIn, at + 1) },
            )
        }
    }

    override suspend fun reopenNominations(id: String) = changing("reopenNominations $id") {
        round(id, may = { it.isAdmin }) { its, _ -> if (its.round.status == VoteStatus.Voting) its.copy(round = its.round.copy(status = VoteStatus.Nominating), ballot = emptyList(), votesIn = 0) else its }
    }

    override suspend fun cancelRound(id: String) = changing("cancelRound $id") { round(id, may = { it.isAdmin }) { its, _ -> if (its.round.status == VoteStatus.Closed) throw yours else null } }

    override suspend fun nominate(roundId: String, bookId: String, pitch: String?) = changing("nominate $roundId $bookId $pitch") {
        round(roundId, refused("nominations are closed")) { its, clubId ->
            if (its.round.status != VoteStatus.Nominating) throw refused("nominations are closed")
            if (its.nominations.any { it.book.id == bookId }) throw BackendError(409, RoundsBackend.THERE_ALREADY, "duplicate")
            if (its.nominations.count { it.byId == ME && !it.club } >= its.round.each) throw refused("you have used all your nominations")
            val book = (votable[clubId].orEmpty() + wishes[clubId].orEmpty()).find { it.book.id == bookId }?.book ?: bookOf(bookId)
            its.copy(nominations = its.nominations + put(roundId, asked.size, book, false, pitch))
        }
    }

    override suspend fun withdraw(nominationId: String) = changing("withdraw $nominationId") {
        val its = votes.values.flatten().find { round -> round.nominations.any { it.id == nominationId } } ?: throw yours
        round(its.round.id) { round, clubId ->
            val one = round.nominations.first { it.id == nominationId }
            if (clubs.first { it.id == clubId }.role.isAdmin || (one.byId == ME && round.round.status == VoteStatus.Nominating)) round.copy(nominations = round.nominations - one) else throw yours
        }
    }

    override suspend fun castBallot(roundId: String, order: List<String>) = changing("castBallot $roundId $order") {
        round(roundId, refused("only club members can vote")) { its, _ ->
            if (its.round.status != VoteStatus.Voting) throw refused("voting is not open")
            if (order.any { id -> its.nominations.none { it.id == id } }) throw odd("not in this round")
            its.copy(ballot = order, votesIn = its.votesIn + if (its.ballot.isEmpty()) 1 else 0)
        }
    }

    override suspend fun nominateTop(clubId: String, count: Int) = changing("nominateTop $clubId $count") {
        if (clubs.none { it.id == clubId && it.role.isAdmin }) throw yours
        val open = roundsIn(clubId).find { it.round.status != VoteStatus.Closed }
        if (open?.round?.status == VoteStatus.Voting) throw odd("voting is already open")
        val there = open?.nominations.orEmpty().mapTo(HashSet()) { it.book.id }
        val top = wishes[clubId].orEmpty().filter { !it.inClub && it.book.id !in there }.take(count).ifEmpty { throw odd("no overlaps to nominate yet") }
        val id = open?.round?.id ?: "round-${votes.values.sumOf { it.size } + 1}"
        if (open == null) votes = votes + (clubId to listOf(RoundDetail(VoteRound(id, "From our wishlists", VoteStatus.Nominating, 2), emptyList())) + votes[clubId].orEmpty())
        round(id) { its, _ -> its.copy(nominations = its.nominations + top.mapIndexed { at, wish -> put(id, asked.size + at, wish.book, true, "On ${wish.wantedBy.size} wishlists") }) }
        wishes = wishes + (clubId to wishes.getValue(clubId).map { wish -> if (top.any { it.key == wish.key }) wish.copy(nominated = true) else wish })
    }

    override suspend fun newComments(clubId: String): Map<String, Int> {
        ask("newComments $clubId")
        return fresh
    }

    override suspend fun setClubCover(clubBookId: String, coverUrl: String?) = changing("setClubCover $clubBookId $coverUrl") {
        changesBooks(clubOf(clubBookId)) { club ->
            fun ClubBook.covered() = if (id == clubBookId) copy(book = book.copy(coverUrl = coverUrl)) else this
            club.copy(books = club.books.map { it.covered() }, finished = club.finished.map { it.covered() })
        }
        talks = talks.mapValues { (id, talk) -> if (id == clubBookId) talk.copy(book = talk.book.copy(coverUrl = coverUrl)) else talk }
        clubCards = clubCards.mapValues { (_, card) -> if (card.clubBookId == clubBookId) card.copy(book = card.book?.copy(coverUrl = coverUrl)) else card }
    }

    override suspend fun goodreadsFile(): ByteArray {
        ask("goodreadsFile")
        return file
    }
}
