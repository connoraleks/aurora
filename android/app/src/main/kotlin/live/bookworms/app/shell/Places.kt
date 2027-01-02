package live.bookworms.app.shell

import android.os.Bundle
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateList
import androidx.navigation3.runtime.NavKey
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import live.bookworms.app.data.BookDetails
import live.bookworms.app.data.MoreLike
import live.bookworms.app.friends.NumbersReader
import live.bookworms.app.library.Layout
import live.bookworms.app.push.TappedAlert
import live.bookworms.app.social.SocialPart
import live.bookworms.rules.AppPlace
import live.bookworms.rules.Author
import live.bookworms.rules.BookKind
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.NumbersChart
import live.bookworms.rules.Panel
import live.bookworms.rules.Person
import live.bookworms.rules.Screen
import live.bookworms.rules.StackRef
import live.bookworms.rules.WebLink

enum class Tab { Home, Library, Social, You, Search }

/** A [panel] of somebody's page, which it's to open at. */
data class Landing(val username: String, val panel: Panel)

/** Where a tab starts. Pages opened on it go on top. */
data class FirstPage(val tab: Tab) : NavKey

/** A page that lies on a tab's first one. They are kept, so each has a name that never changes. */
@Serializable
sealed interface OpenedPage : NavKey {
    /** The book it's about, if it's about one of yours. */
    val bookId: String? get() = null

    /** It has the foot of the screen to itself: no tabs there, and no timer. */
    val footed: Boolean get() = false
}

@Serializable
@SerialName("book")
data class BookKey(override val bookId: String) : OpenedPage

/** A book's chapter lists. */
@Serializable
@SerialName("chapters")
data class ChaptersKey(override val bookId: String) : OpenedPage

/** An author, with what's known of them where their name was tapped. */
@Serializable
@SerialName("author")
data class AuthorKey(val name: String, val openLibraryKey: String? = null, val years: String? = null, val photoUrl: String? = null) : OpenedPage {
    constructor(author: Author) : this(author.name, author.openLibraryKey, author.years, author.photoUrl)
}

/** Discover narrowed to a [genre], from a book that has it. */
@Serializable
@SerialName("discover")
data class DiscoverKey(val genre: String) : OpenedPage

/** Books like one. It isn't gone with your copy of it. */
@Serializable
@SerialName("more like")
data class MoreLikeKey(val title: String, val authors: List<String>, val likeId: String? = null, val openLibraryId: String? = null) : OpenedPage {
    constructor(like: MoreLike) : this(like.title, like.authors, like.bookId, like.openLibraryId)

    val like get() = MoreLike(title, authors, likeId, openLibraryId)
}

/** A series of books, by its name and who wrote it. */
@Serializable
@SerialName("book series")
data class BookSeriesKey(val name: String, val author: String? = null) : OpenedPage

/** A comic's run, as the search found it. */
@Serializable
@SerialName("series")
data class SeriesKey(val series: ComicSeries) : OpenedPage

/** One of your stacks. */
@Serializable
@SerialName("stack")
data class StackKey(val stackId: String) : OpenedPage

/** All of a series that you have, as Stack series stacks it: its books, its comics, or both. */
@Serializable
@SerialName("series stack")
data class SeriesStackKey(val series: String, val kind: BookKind? = null) : OpenedPage

/** Every book award. */
@Serializable
@SerialName("awards")
data object AwardsKey : OpenedPage

/** One award, open at a prize and a decade if a book led there. */
@Serializable
@SerialName("award")
data class AwardKey(val slug: String, val name: String, val category: String? = null, val decade: Int? = null) : OpenedPage {
    constructor(award: BookDetails.Award) : this(award.award, award.name, award.category, award.year / 10 * 10)
}

/** Bringing your books in from another app. */
@Serializable
@SerialName("import")
data object ImportKey : OpenedPage

/** All your numbers. */
@Serializable
@SerialName("stats")
data object StatsKey : OpenedPage

/** Your log, a month at a time, open at a [day] or at this month. */
@Serializable
@SerialName("history")
data class HistoryKey(val day: String? = null) : OpenedPage

/** Everything you're aiming for. */
@Serializable
@SerialName("goals")
data object GoalsKey : OpenedPage

/** Your books in numbers, or a [reader]'s. */
@Serializable
@SerialName("numbers")
data class NumbersKey(val reader: NumbersReader? = null) : OpenedPage

/** The books behind one of those: the one with this [key] in its [chart], of a year or "all". */
@Serializable
@SerialName("numbers books")
data class NumbersBooksKey(val scope: String, val chart: NumbersChart, val key: String = "", val reader: NumbersReader? = null) : OpenedPage

/** All your achievements, or a [reader]'s, with the one that led there on top ([opensOn], its key). */
@Serializable
@SerialName("trophies")
data class TrophiesKey(val reader: NumbersReader? = null, val opensOn: String? = null) : OpenedPage

/** Your settings and your account. */
@Serializable
@SerialName("settings")
data object SettingsKey : OpenedPage

/** The same, open at who may see what of yours. */
@Serializable
@SerialName("privacy")
data object PrivacyKey : OpenedPage

/** Your own page, for changing it. */
@Serializable
@SerialName("customize")
data object CustomizeKey : OpenedPage

/** Everything that came out. */
@Serializable
@SerialName("news")
data object NewsKey : OpenedPage

/** What's new for you, and what was. */
@Serializable
@SerialName("notifications")
data object NotificationsKey : OpenedPage

/** A club's chat, or your messages with a friend. */
@Serializable
@SerialName("chat")
data class ChatKey(val conversation: String) : OpenedPage {
    override val footed get() = true
}

/** Your messages with a friend, until it's known which chat that is. It takes this page's place. */
@Serializable
@SerialName("write to")
data class WriteToKey(val personId: String, val username: String, val name: String) : OpenedPage {
    override val footed get() = true
}

/** A club's chat, until it's known which that is. It takes this page's place. */
@Serializable
@SerialName("club chat")
data class ClubChatKey(val clubId: String) : OpenedPage {
    override val footed get() = true
}

/** Your favorite genres, from your settings. */
@Serializable
@SerialName("genres")
data object GenresKey : OpenedPage

/** Where what's known of your books comes from. */
@Serializable
@SerialName("credits")
data object CreditsKey : OpenedPage

/** Whose work is in the app. */
@Serializable
@SerialName("acknowledgements")
data object AcknowledgementsKey : OpenedPage

/** How to log from a screenshot of Audible. */
@Serializable
@SerialName("audible")
data object AudibleKey : OpenedPage

/** The license of one of those. */
@Serializable
@SerialName("notice")
data class NoticeKey(val name: String) : OpenedPage

/** The vote on what you read next. */
@Serializable
@SerialName("pick")
data object PickVoteKey : OpenedPage

/** All your people, or [find] somebody new among them. */
@Serializable
@SerialName("people")
data class PeopleKey(val find: Boolean = false) : OpenedPage

/** Somebody's own page. */
@Serializable
@SerialName("person")
data class PersonKey(val username: String) : OpenedPage

/** A stack in somebody's bookcase, or what they're reading now when it names none. [layout]: how the books stood that led there. */
@Serializable
@SerialName("their stack")
data class TheirStackKey(val username: String, val stackId: String? = null, val series: String? = null, val kind: BookKind? = null, val layout: Layout = Layout.Covers) : OpenedPage {
    constructor(username: String, stack: StackRef?, kind: BookKind?, layout: Layout) : this(username, (stack as? StackRef.Own)?.id, (stack as? StackRef.OfSeries)?.key, kind, layout)
}

/** The review of a copy, with its replies. [shown]: you had asked to see it past your spoiler shield. */
@Serializable
@SerialName("review")
data class ReviewKey(val copyId: String, val shown: Boolean = false) : OpenedPage

/** A shelf with a page of its own, yours or somebody's. */
@Serializable
@SerialName("shelf")
data class ShelfKey(val id: String, /** It opens there. */ val atReplies: Boolean = false) : OpenedPage

/** A club you're in. */
@Serializable
@SerialName("club")
data class ClubKey(val clubId: String) : OpenedPage

/** Who is in it, and how much they read. */
@Serializable
@SerialName("club people")
data class ClubPeopleKey(val clubId: String) : OpenedPage

/** What it's called and who runs it, and the way out of it. */
@Serializable
@SerialName("club settings")
data class ClubSettingsKey(val clubId: String, /** It opens there. */ val atSwitches: Boolean = false) : OpenedPage

/** What it reads now and next, and all it has read. */
@Serializable
@SerialName("club books")
data class ClubBooksKey(val clubId: String) : OpenedPage

/** What it says about one of its books. */
@Serializable
@SerialName("club discussion")
data class DiscussionKey(val clubId: String, val clubBookId: String) : OpenedPage

/** When it meets, and when it did. */
@Serializable
@SerialName("club meetings")
data class ClubMeetingsKey(val clubId: String) : OpenedPage

/** What it asks itself. */
@Serializable
@SerialName("club polls")
data class PollsKey(val clubId: String) : OpenedPage

/** How it picks its next book. */
@Serializable
@SerialName("club vote")
data class VoteKey(val clubId: String) : OpenedPage

/** Where its books stand, the free ones with them. */
@Serializable
@SerialName("club library")
data class LibraryKey(val clubId: String) : OpenedPage

/** What it wants to read in a [year], or in the one it's about now. */
@Serializable
@SerialName("club goal")
data class ClubGoalKey(val clubId: String, val year: Int? = null) : OpenedPage

/** Each of your clubs' goals. */
@Serializable
@SerialName("club goals")
data object ClubGoalsKey : OpenedPage

/** The weekly league and your duels, or how last week's ended. */
@Serializable
@SerialName("league")
data class LeagueKey(val lastWeek: Boolean = false) : OpenedPage

/** A book you read together with friends. */
@Serializable
@SerialName("buddy read")
data class BuddyReadKey(val id: String) : OpenedPage

/** What your friends would lend you. */
@Serializable
@SerialName("lending")
data object LendingKey : OpenedPage

/** One friend's copy: who has it, who waits, and asking for it. */
@Serializable
@SerialName("borrow")
data class BorrowKey(val copyId: String) : OpenedPage

/** The lists its members bring. */
@Serializable
@SerialName("club wishlists")
data class WishlistsKey(val clubId: String) : OpenedPage

/** One of those times. */
@Serializable
@SerialName("club meeting")
data class MeetingKey(val clubId: String, val meetingId: String) : OpenedPage

/** What its members reported, for who runs it. */
@Serializable
@SerialName("club reports")
data class ClubReportsKey(val clubId: String) : OpenedPage

/** What a page is called in the usage stats, or null for one the iPhone doesn't count either. [discovering]: the Library is open at Discover. [social]: where Social is open. */
internal fun screenOf(page: NavKey, discovering: Boolean = false, social: SocialPart = SocialPart.Friends): Screen? = when (page) {
    is FirstPage -> when (page.tab) {
        Tab.Home -> Screen.Home
        Tab.Library -> if (discovering) Screen.Discover else Screen.Library
        Tab.Social -> when (social) {
            SocialPart.Friends -> Screen.Friends
            SocialPart.Clubs -> Screen.Clubs
            SocialPart.Messages -> Screen.Messages
        }
        Tab.Search -> Screen.Search
        Tab.You -> Screen.Profile
    }
    is OpenedPage -> when (page) {
        is BookKey -> Screen.Book
        is AuthorKey -> Screen.Author
        is DiscoverKey, is MoreLikeKey -> Screen.Discover
        is BookSeriesKey, is SeriesKey -> Screen.Series
        AwardsKey, is AwardKey -> Screen.Awards
        ImportKey -> Screen.Import
        StatsKey -> Screen.Stats
        is HistoryKey -> Screen.ReadingHistory
        GoalsKey -> Screen.Goals
        is NumbersKey, is NumbersBooksKey -> Screen.BooksInNumbers
        is TrophiesKey -> Screen.Trophies
        SettingsKey, PrivacyKey -> Screen.Settings
        CustomizeKey -> Screen.CustomizePage
        NewsKey -> Screen.WhatsNew
        NotificationsKey -> Screen.Notifications
        is ChatKey, is WriteToKey, is ClubChatKey -> Screen.Chat
        AcknowledgementsKey -> Screen.Acknowledgements
        PickVoteKey -> Screen.HelpMePick
        is PeopleKey -> Screen.People
        is PersonKey -> Screen.Profile
        is ReviewKey -> Screen.Review
        is ShelfKey -> Screen.Shelf
        is ClubKey -> Screen.Club
        is ClubPeopleKey -> Screen.ClubMembers
        is ClubSettingsKey -> Screen.ClubSettings
        is ClubBooksKey -> Screen.ClubBooks
        is DiscussionKey -> Screen.ClubDiscussion
        is ClubMeetingsKey -> Screen.ClubMeetings
        is PollsKey -> Screen.ClubPolls
        is VoteKey -> Screen.ClubVote
        is WishlistsKey -> Screen.ClubWishlists
        is LibraryKey -> Screen.ClubLibrary
        is ClubGoalKey, ClubGoalsKey -> Screen.ClubGoal
        is LeagueKey -> Screen.League
        is BuddyReadKey -> Screen.BuddyRead
        LendingKey, is BorrowKey -> Screen.LendingShelf
        is ChaptersKey, is StackKey, is SeriesStackKey, is TheirStackKey, GenresKey, CreditsKey, is NoticeKey, AudibleKey, is ClubReportsKey, is MeetingKey -> null
    }
    else -> null
}

/**
 * Where you are in the app: the open tab, and the pages opened on each. They come back after the
 * phone closed the app, for the account that was on them and nobody else.
 */
class Places {
    var tab by mutableStateOf(Tab.Home)
        private set

    /** Goes up with each tap on the open tab when it's on its first page already, which then goes to its top. */
    var toTop by mutableIntStateOf(0)
        private set

    /** Search was opened to look for this, or for any book when it's empty, and hasn't begun yet. */
    var finding by mutableStateOf<String?>(null)
        private set

    /** The Library is open at Discover, not at your own books. */
    var discovering by mutableStateOf(false)
        private set

    /** Where Social is open. */
    var social by mutableStateOf(SocialPart.Friends)
        private set

    /** Social was opened for the newest cheer you got, and hasn't found it yet. */
    var cheering by mutableStateOf(false)
        private set

    /** You're joining a club with this invite's code. It's empty until you typed one, and null when you aren't or look at a book of it. */
    val joining: String? get() = invite.takeIf { peeked == null }
    private var invite by mutableStateOf<String?>(null)

    /** A page that lies over the invite: one of its books, on this tab. The invite is back when that page closes before you, and gone once you went elsewhere. */
    private var peeked by mutableStateOf<Pair<Tab, OpenedPage>?>(null)

    private fun join(code: String?) {
        peeked = null
        invite = code
    }

    /** Somebody's page was opened to show this, and hasn't yet. Whoever goes on meanwhile isn't taken there later. */
    var landing by mutableStateOf<Landing?>(null)
        private set

    /** A link was followed since the app started, so whoever is here came for that. */
    var led = false
        private set

    /** The tab that sent you to Search. */
    private var from by mutableStateOf<Tab?>(null)

    /** Where Back leads from the open tab's first page. */
    val under: Tab get() = from?.takeIf { tab == Tab.Search } ?: Tab.Home

    private val stacks = Tab.entries.associateWith { mutableStateListOf<NavKey>(FirstPage(it)) }
    private var owner: String? = null

    fun stack(tab: Tab): SnapshotStateList<NavKey> = stacks.getValue(tab)

    /** A tap on a tab. On the open one it goes back to its first page, and from there to that one's top. */
    fun select(tab: Tab) {
        landing = null
        from = null
        when {
            tab != this.tab -> this.tab = tab
            stack(tab).size > 1 -> toFirstPage(tab)
            else -> toTop++
        }
    }

    /** Puts a page on the open tab. A second tap on the same cover does nothing, and one that's open further down comes up. */
    fun open(page: OpenedPage) {
        landing = null
        val pages = stack(tab)
        if (pages.last() == page) return
        pages -= page
        pages += page
    }

    fun chat(conversation: String) = open(ChatKey(conversation))

    /** To a club's chat: the one that's [known] to be it, or whichever it turns out to be. */
    fun clubChat(clubId: String, known: String?) = open(if (known != null) ChatKey(known) else ClubChatKey(clubId))

    /** To your messages with [person]: the chat that's [known] to be it, or whichever it turns out to be. */
    fun writeTo(person: Person, known: String? = null) = open(if (known != null) ChatKey(known) else WriteToKey(person.id, person.username, person.displayName))

    /** It's this [conversation] that [asked] was for. Whoever went on meanwhile finds it where they left that page. */
    fun found(asked: OpenedPage, conversation: String) {
        val chat = ChatKey(conversation)
        for (pages in stacks.values) {
            if (asked !in pages) continue
            pages -= chat
            pages[pages.indexOf(asked)] = chat
        }
        uncovered()
    }

    /** Opens somebody's page at a [panel]. */
    fun land(username: String, panel: Panel) {
        open(PersonKey(username))
        landing = Landing(username, panel)
    }

    /** The same for your own, which is a tab. */
    private fun landOnYours(you: String, panel: Panel) {
        tab = Tab.You
        from = null
        toFirstPage(tab)
        landing = Landing(you, panel)
    }

    fun landed() {
        landing = null
    }

    /** To what a [link] from outside the app is about, on Home, or with your clubs. The other tabs stay as they are. */
    fun follow(link: WebLink) {
        led = true
        if (link is WebLink.Join || link is WebLink.ClubGoal || link is WebLink.Goals) {
            clubs()
        } else {
            tab = Tab.Home
            from = null
        }
        to(link)
    }

    /** Its page, over what's open. */
    private fun to(link: WebLink) = when (link) {
        is WebLink.Book -> open(BookKey(link.id))
        is WebLink.Person -> open(PersonKey(link.username))
        WebLink.Audible -> open(AudibleKey)
        is WebLink.ClubGoal -> open(ClubGoalKey(link.clubId, link.year))
        WebLink.Goals -> open(ClubGoalsKey)
        is WebLink.Shelf -> open(ShelfKey(link.id, link.replies))
        is WebLink.Join -> join(link.code)
    }

    /** An alert that was tapped, until the way was led to what it's about. */
    var tapped by mutableStateOf<TappedAlert?>(null)
        private set

    fun follow(alert: TappedAlert) {
        led = true
        tapped = alert
    }

    fun answered() {
        tapped = null
    }

    /**
     * To what's new in the app at a [place]: over what's open, so Back leads there again, or to
     * the part of Social that shows it. [you]: your username, whose page is a tab.
     */
    fun open(place: AppPlace, you: String? = null) = when (place) {
        is AppPlace.Linked -> to(place.link)
        is AppPlace.Guestbook -> if (place.username == you) landOnYours(you, Panel.Guestbook) else land(place.username, Panel.Guestbook)
        AppPlace.Friends -> friends()
        AppPlace.Cheers -> cheers()
        AppPlace.Clubs -> clubs()
        AppPlace.League -> open(LeagueKey())
        AppPlace.Borrowing -> open(LendingKey)
        AppPlace.Lending -> tagged()
        is AppPlace.BuddyRead -> open(BuddyReadKey(place.id))
        is AppPlace.Review -> open(ReviewKey(place.copy))
        is AppPlace.Club -> open(ClubKey(place.id))
        is AppPlace.Discussion -> open(DiscussionKey(place.clubId, place.clubBookId))
        is AppPlace.Meetings -> open(ClubMeetingsKey(place.clubId))
        is AppPlace.Meeting -> open(MeetingKey(place.clubId, place.id))
        is AppPlace.Vote -> open(VoteKey(place.clubId))
        is AppPlace.Polls -> open(PollsKey(place.clubId))
        is AppPlace.Library -> open(LibraryKey(place.clubId))
        AppPlace.Messages -> messages()
        is AppPlace.Chat -> chat(place.id)
        // The website's own page.
        AppPlace.Reports -> {}
    }

    /** Your own page is the You tab's first. Whoever sent you a link to it didn't say it was yours. */
    fun mine(username: String) {
        val own = PersonKey(username)
        if (stack(tab).last() == own) {
            select(Tab.You)
            toFirstPage(Tab.You)
        }
        close(own)
    }

    /** To Search, for [words] or ready to look for any book, with the way back to this tab. */
    fun find(words: String = "") {
        landing = null
        val here = tab
        tab = Tab.Search
        toFirstPage(tab)
        from = here
        finding = words
    }

    fun found() {
        finding = null
    }

    /** The Library's other half. */
    fun turn(discovering: Boolean) {
        this.discovering = discovering
    }

    /** To another part of Social. */
    fun turn(social: SocialPart) {
        this.social = social
    }

    /** To the cheers you got, among what your friends do. */
    fun cheers() {
        friends()
        cheering = true
    }

    fun cheered() {
        cheering = false
    }

    /** To what your friends do. */
    fun friends() = to(SocialPart.Friends)

    /** To your clubs. */
    fun clubs() = to(SocialPart.Clubs)

    /** To your chats with friends and clubs. */
    fun messages() = to(SocialPart.Messages)

    private fun to(part: SocialPart) {
        landing = null
        tab = Tab.Social
        from = null
        toFirstPage(tab)
        social = part
    }

    /** To join a club, with a code you still have to type. */
    fun join() = join("")

    fun joined() = join(null)

    /** To a [page] from the invite with this [code], which is back once the page is gone. */
    fun peek(code: String, page: OpenedPage) {
        open(page)
        invite = code
        peeked = tab to page
    }

    /** To a club, or over it to its vote. */
    fun openClub(clubId: String, toVote: Boolean) {
        open(ClubKey(clubId))
        if (toVote) open(VoteKey(clubId))
    }

    /** To the Library, at Discover. */
    fun discover() {
        landing = null
        tab = Tab.Library
        from = null
        toFirstPage(tab)
        discovering = true
    }

    /** To the Library, at your own books: all of them, or those a tag or another way there picked out. */
    fun tagged() {
        discover()
        discovering = false
    }

    /** A book left your library, and its pages go wherever they're open. */
    fun leave(bookId: String) {
        takeOff { it is OpenedPage && it.bookId == bookId }
    }

    /** You and [person] don't see each other anymore, so what's open of theirs goes. */
    fun leave(person: Person) {
        takeOff {
            when (it) {
                is PersonKey -> it.username == person.username
                is WriteToKey -> it.personId == person.id
                is TheirStackKey -> it.username == person.username
                is NumbersKey -> it.reader?.id == person.id
                is NumbersBooksKey -> it.reader?.id == person.id
                is TrophiesKey -> it.reader?.id == person.id
                else -> false
            }
        }
    }

    /** You aren't in a club anymore, so what's open of it goes. False when nothing was. */
    fun leaveClub(clubId: String): Boolean = takeOff {
        when (it) {
            is ClubKey -> it.clubId == clubId
            is ClubPeopleKey -> it.clubId == clubId
            is ClubSettingsKey -> it.clubId == clubId
            is ClubReportsKey -> it.clubId == clubId
            is ClubChatKey -> it.clubId == clubId
            is ClubBooksKey -> it.clubId == clubId
            is DiscussionKey -> it.clubId == clubId
            is ClubMeetingsKey -> it.clubId == clubId
            is MeetingKey -> it.clubId == clubId
            is PollsKey -> it.clubId == clubId
            is VoteKey -> it.clubId == clubId
            is WishlistsKey -> it.clubId == clubId
            is LibraryKey -> it.clubId == clubId
            is ClubGoalKey -> it.clubId == clubId
            else -> false
        }
    }

    /** What a page showed is gone, and the page goes wherever it's open. */
    fun close(page: OpenedPage) {
        takeOff { it == page }
    }

    /** Takes these pages off every tab. False when none was open. */
    private fun takeOff(which: (NavKey) -> Boolean): Boolean {
        val open = Tab.entries.count { stack(it).removeAll(which) } > 0
        uncovered()
        return open
    }

    /** The page over the invite may have closed. */
    private fun uncovered() {
        val (on, page) = peeked ?: return
        if (page !in stack(on)) join(invite.takeIf { on == tab })
    }

    /** Closes the top page, else goes to Home. False when there's nothing left but to leave the app. */
    fun back(): Boolean {
        landing = null
        val pages = stack(tab)
        when {
            pages.size > 1 -> {
                pages.removeAt(pages.lastIndex)
                uncovered()
            }
            tab != Tab.Home -> {
                tab = under
                from = null
            }
            else -> return false
        }
        return true
    }

    /** [owner] is signed in: what was kept stays if it was theirs. */
    fun restore(owner: String) {
        if (owner != this.owner) forget()
        this.owner = owner
    }

    fun forget() {
        owner = null
        tab = Tab.Home
        from = null
        finding = null
        discovering = false
        social = SocialPart.Friends
        cheering = false
        joined()
        landing = null
        led = false
        Tab.entries.forEach(::toFirstPage)
    }

    private fun toFirstPage(tab: Tab) {
        stack(tab).run { removeRange(1, size) }
        if (peeked?.first == tab) join(null)
    }

    fun save() = Bundle().apply {
        putString(OWNER, owner)
        putString(TAB, tab.name)
        putString(FROM, from?.name)
        putBoolean(DISCOVERING, discovering)
        putString(SOCIAL, social.name)
        putString(JOINING, invite)
        peeked?.let { (tab, page) ->
            putString(PEEKED_ON, tab.name)
            putString(PEEKED, Json.encodeToString(page))
        }
        for (tab in Tab.entries) {
            putStringArrayList(PAGES + tab.name, ArrayList(stack(tab).filterIsInstance<OpenedPage>().map { Json.encodeToString(it) }))
        }
    }

    companion object {
        private const val OWNER = "owner"
        private const val TAB = "tab"
        private const val FROM = "from"
        private const val DISCOVERING = "discovering"
        private const val SOCIAL = "social"
        private const val JOINING = "joining"
        private const val PEEKED_ON = "peeked on"
        private const val PEEKED = "peeked"
        private const val PAGES = "pages "

        fun of(saved: Bundle?) = Places().apply {
            owner = saved?.getString(OWNER)
            tab = Tab.entries.find { it.name == saved?.getString(TAB) } ?: Tab.Home
            from = Tab.entries.find { it.name == saved?.getString(FROM) }
            discovering = saved?.getBoolean(DISCOVERING) == true
            social = SocialPart.entries.find { it.name == saved?.getString(SOCIAL) } ?: SocialPart.Friends
            invite = saved?.getString(JOINING)
            peeked = Tab.entries.find { it.name == saved?.getString(PEEKED_ON) }?.let { on -> saved?.getString(PEEKED)?.let(::page)?.let { on to it } }
            for (tab in Tab.entries) stack(tab) += saved?.getStringArrayList(PAGES + tab.name).orEmpty().mapNotNull(::page)
        }

        /** Null for one this version of the app doesn't have. */
        private fun page(saved: String): OpenedPage? = try {
            Json.decodeFromString<OpenedPage>(saved)
        } catch (_: SerializationException) {
            null
        }
    }
}
