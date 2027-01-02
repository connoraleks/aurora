package live.bookworms.app.shell

import androidx.compose.animation.AnimatedContentTransitionScope
import androidx.compose.animation.AnimatedContentTransitionScope.SlideDirection
import androidx.compose.animation.ContentTransform
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.navigation3.rememberViewModelStoreNavEntryDecorator
import androidx.navigation3.runtime.NavEntry
import androidx.navigation3.runtime.NavKey
import androidx.navigation3.runtime.rememberDecoratedNavEntries
import androidx.navigation3.runtime.rememberSaveableStateHolderNavEntryDecorator
import androidx.navigation3.scene.Scene
import androidx.navigation3.ui.NavDisplay
import java.io.Serializable
import java.time.LocalDateTime
import java.time.ZoneId
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import live.bookworms.app.BuildConfig
import live.bookworms.app.author.AuthorModel
import live.bookworms.app.author.AuthorScreen
import live.bookworms.app.awards.AwardModel
import live.bookworms.app.awards.AwardPage
import live.bookworms.app.awards.AwardsModel
import live.bookworms.app.awards.AwardsPage
import live.bookworms.app.book.BookCrowd
import live.bookworms.app.book.BookModel
import live.bookworms.app.book.BookPage
import live.bookworms.app.book.ChaptersModel
import live.bookworms.app.book.ChaptersPage
import live.bookworms.app.clubs.ChooseClubBookSheet
import live.bookworms.app.clubs.ClubBooksPage
import live.bookworms.app.clubs.ClubCardSheet
import live.bookworms.app.clubs.ClubCare
import live.bookworms.app.clubs.ClubDoors
import live.bookworms.app.clubs.ClubGoalModel
import live.bookworms.app.clubs.ClubGoalPage
import live.bookworms.app.clubs.ClubGoalsModel
import live.bookworms.app.clubs.ClubGoalsPage
import live.bookworms.app.clubs.ClubInvites
import live.bookworms.app.clubs.ClubLibraryModel
import live.bookworms.app.clubs.ClubModel
import live.bookworms.app.clubs.ClubPage
import live.bookworms.app.clubs.ClubPeople
import live.bookworms.app.clubs.ClubReads
import live.bookworms.app.clubs.ClubReports
import live.bookworms.app.clubs.ClubReportsPage
import live.bookworms.app.clubs.ClubSettingsPage
import live.bookworms.app.clubs.ClubStore
import live.bookworms.app.clubs.ClubsHere
import live.bookworms.app.clubs.DecorateSheet
import live.bookworms.app.clubs.DiscussionModel
import live.bookworms.app.clubs.DiscussionPage
import live.bookworms.app.clubs.InvitePeopleSheet
import live.bookworms.app.clubs.JoinClubSheet
import live.bookworms.app.clubs.LibraryPage
import live.bookworms.app.clubs.MeetingPage
import live.bookworms.app.clubs.MeetingsModel
import live.bookworms.app.clubs.MeetingsPage
import live.bookworms.app.clubs.OpenVotes
import live.bookworms.app.clubs.PastBooksSheet
import live.bookworms.app.clubs.PollsModel
import live.bookworms.app.clubs.PollsPage
import live.bookworms.app.clubs.ShowingModel
import live.bookworms.app.clubs.StartClubSheet
import live.bookworms.app.clubs.VoteModel
import live.bookworms.app.clubs.VotePage
import live.bookworms.app.clubs.WishlistsModel
import live.bookworms.app.clubs.WishlistsPage
import live.bookworms.app.clubs.YourQuestsModel
import live.bookworms.app.data.Backend
import live.bookworms.app.data.ProfileChanges
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.saved
import live.bookworms.app.design.AppThemeStore
import live.bookworms.app.design.IconMetrics
import live.bookworms.app.design.LocalIconMetrics
import live.bookworms.app.design.LocalShelfLook
import live.bookworms.app.design.NO_BROWSER
import live.bookworms.app.design.PictureFile
import live.bookworms.app.design.keepPicture
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.openInBrowser
import live.bookworms.app.design.openLink
import live.bookworms.app.design.page
import live.bookworms.app.discover.DiscoverModel
import live.bookworms.app.discover.DiscoverPage
import live.bookworms.app.discover.Dismissals
import live.bookworms.app.discover.MoreLikeModel
import live.bookworms.app.discover.MoreLikePage
import live.bookworms.app.discover.MoreLikeThis
import live.bookworms.app.discover.NextReadCard
import live.bookworms.app.discover.NextReadModel
import live.bookworms.app.discover.SeenSuggestions
import live.bookworms.app.discover.SuggestionDoors
import live.bookworms.app.discover.SuggestionParts
import live.bookworms.app.discover.Tastes
import live.bookworms.app.finish.FinishOverlay
import live.bookworms.app.finish.FinishStyle
import live.bookworms.app.friends.ActivityStore
import live.bookworms.app.friends.AuthorPhotos
import live.bookworms.app.friends.BorrowPage
import live.bookworms.app.friends.BuddyPage
import live.bookworms.app.friends.BuddyStore
import live.bookworms.app.friends.ChallengeSheet
import live.bookworms.app.friends.CustomizePage
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.LeagueDoors
import live.bookworms.app.friends.LeaguePage
import live.bookworms.app.friends.LeagueStore
import live.bookworms.app.friends.LendingDoors
import live.bookworms.app.friends.LendingHere
import live.bookworms.app.friends.LendingPage
import live.bookworms.app.friends.LendingStore
import live.bookworms.app.friends.NotesStore
import live.bookworms.app.friends.NumbersReader
import live.bookworms.app.friends.OwnPage
import live.bookworms.app.friends.PageParts
import live.bookworms.app.friends.PageStep
import live.bookworms.app.friends.PageSteps
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.friends.PeopleModel
import live.bookworms.app.friends.PeoplePage
import live.bookworms.app.friends.PersonDoors
import live.bookworms.app.friends.PersonModel
import live.bookworms.app.friends.PersonPage
import live.bookworms.app.friends.QuotesOnPage
import live.bookworms.app.friends.ReviewModel
import live.bookworms.app.friends.ReviewPage
import live.bookworms.app.friends.ShareWithFriendsSheet
import live.bookworms.app.friends.SharedBook
import live.bookworms.app.friends.TheirStackPage
import live.bookworms.app.friends.Trophies
import live.bookworms.app.friends.TrophiesModel
import live.bookworms.app.friends.TrophiesPage
import live.bookworms.app.friends.TrophyMoves
import live.bookworms.app.friends.TrophyTeller
import live.bookworms.app.friends.YourPage
import live.bookworms.app.friends.rememberYours
import live.bookworms.app.friends.scheduleSource
import live.bookworms.app.goals.Goals
import live.bookworms.app.goals.GoalsPage
import live.bookworms.app.home.AlmostThere
import live.bookworms.app.home.CardClubs
import live.bookworms.app.home.GettingStarted
import live.bookworms.app.home.HomeCards
import live.bookworms.app.home.HomeFriends
import live.bookworms.app.home.HomeScreen
import live.bookworms.app.importing.ImportModel
import live.bookworms.app.importing.ImportPage
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.BookMenus
import live.bookworms.app.library.Drops
import live.bookworms.app.library.FillShelf
import live.bookworms.app.library.Layout
import live.bookworms.app.library.LibraryModel
import live.bookworms.app.library.LibraryScreen
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Pickers
import live.bookworms.app.library.SelectionBar
import live.bookworms.app.library.SeriesStackModel
import live.bookworms.app.library.SeriesStackPage
import live.bookworms.app.library.ShelfLooks
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.SpineColors
import live.bookworms.app.library.StackPage
import live.bookworms.app.library.StackStore
import live.bookworms.app.library.TagStore
import live.bookworms.app.library.rememberSeveral
import live.bookworms.app.log.LocalProgressUnit
import live.bookworms.app.making.AtTheStart
import live.bookworms.app.making.MakeItYours
import live.bookworms.app.making.MakeItYoursSheet
import live.bookworms.app.making.MakingParts
import live.bookworms.app.making.Start
import live.bookworms.app.messages.ChatDoors
import live.bookworms.app.messages.ChatModel
import live.bookworms.app.messages.ChatPage
import live.bookworms.app.messages.ChatsStore
import live.bookworms.app.messages.MessageDoors
import live.bookworms.app.messages.WriteToPage
import live.bookworms.app.news.NewsModel
import live.bookworms.app.news.NewsTeller
import live.bookworms.app.news.ThisPhone
import live.bookworms.app.news.TooOldPage
import live.bookworms.app.news.UpdateCard
import live.bookworms.app.news.UpdateModel
import live.bookworms.app.news.WhatsNewPage
import live.bookworms.app.news.newsDoor
import live.bookworms.app.notifications.Bell
import live.bookworms.app.notifications.LocalBell
import live.bookworms.app.notifications.NewsHere
import live.bookworms.app.notifications.NotificationStore
import live.bookworms.app.notifications.NotificationsPage
import live.bookworms.app.notifications.SeenHere
import live.bookworms.app.notifications.takesDown
import live.bookworms.app.pick.PickVoteModel
import live.bookworms.app.pick.PickVotePage
import live.bookworms.app.push.LocalAlerts
import live.bookworms.app.search.ComicSheet
import live.bookworms.app.search.IssueSaver
import live.bookworms.app.search.SearchDoors
import live.bookworms.app.search.SearchModel
import live.bookworms.app.search.SearchScreen
import live.bookworms.app.search.SeriesModel
import live.bookworms.app.search.SeriesPage
import live.bookworms.app.series.BookSeriesModel
import live.bookworms.app.series.BookSeriesPage
import live.bookworms.app.settings.AccountModel
import live.bookworms.app.settings.AcknowledgementsPage
import live.bookworms.app.settings.AudiblePage
import live.bookworms.app.settings.CreditsPage
import live.bookworms.app.settings.GenresPage
import live.bookworms.app.settings.LocalSettingsDoor
import live.bookworms.app.settings.MyPicture
import live.bookworms.app.settings.NoticePage
import live.bookworms.app.settings.PictureChooser
import live.bookworms.app.settings.ProfileModel
import live.bookworms.app.settings.PublicPagePanel
import live.bookworms.app.settings.SettingsDoors
import live.bookworms.app.settings.SettingsModel
import live.bookworms.app.settings.SettingsPage
import live.bookworms.app.share.MonthWrapModel
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.shelves.ShelfPage
import live.bookworms.app.shelves.ShelfPageModel
import live.bookworms.app.social.SocialPage
import live.bookworms.app.social.SocialPart
import live.bookworms.app.stats.HistoryModel
import live.bookworms.app.stats.HistoryPage
import live.bookworms.app.stats.NumbersBooksPage
import live.bookworms.app.stats.NumbersDoors
import live.bookworms.app.stats.NumbersModel
import live.bookworms.app.stats.NumbersPage
import live.bookworms.app.stats.StatsDoors
import live.bookworms.app.stats.StatsExtras
import live.bookworms.app.stats.StatsPage
import live.bookworms.app.stats.StreakFixModel
import live.bookworms.app.theme.ThemeModel
import live.bookworms.app.theme.ThemeSheet
import live.bookworms.app.timer.StoppedLog
import live.bookworms.app.timer.TimerBar
import live.bookworms.app.timer.TimerModel
import live.bookworms.app.usage.CountScreen
import live.bookworms.app.usage.LocalCounts
import live.bookworms.rules.AppPlace
import live.bookworms.rules.BookKind
import live.bookworms.rules.FoundBook
import live.bookworms.rules.IconSize
import live.bookworms.rules.NumbersChart
import live.bookworms.rules.Panel
import live.bookworms.rules.Person
import live.bookworms.rules.ProgressUnit
import live.bookworms.rules.SearchPlace
import live.bookworms.rules.Seen
import live.bookworms.rules.StackRef
import live.bookworms.rules.ThemeChoices
import live.bookworms.rules.WebLink
import live.bookworms.rules.WhoSees
import live.bookworms.rules.Words

/** From this wide the tabs stand at the side: an open foldable, a tablet, a phone on its side. */
private val Wide = 600.dp

/** The app once you're in: the open tab's pages, and the tabs floating over them. */
@Composable
fun MainScreen(backend: Backend, copies: SavedCopies, account: Account, places: Places, now: () -> LocalDateTime = LocalDateTime::now, themes: AppThemeStore = remember(account) { AppThemeStore(backend, copies) }, phone: ThisPhone = remember(account) { ThisPhone(copies, null, null) }, obey: (stats: Boolean) -> Unit = {}, signOut: () -> Unit) {
    val timer = viewModel(account) { TimerModel(backend, Notes()) }
    val settings = viewModel(account) { SettingsModel(backend, copies, account.userId, timer.notes, obey) { ZoneId.systemDefault().id } }
    val mine = settings.now.collectAsStateWithLifecycle().value?.settings
    CompositionLocalProvider(
        LocalIconMetrics provides if (IconSize.of(mine?.iconSize) == IconSize.Large) IconMetrics.Large else IconMetrics.Standard,
        LocalProgressUnit provides ProgressUnit.of(mine?.progressUnit),
    ) { Everything(backend, copies, account, places, timer, settings, themes, phone, now, signOut) }
}

/** With what you chose for the whole of it. */
@Composable
private fun Everything(backend: Backend, copies: SavedCopies, account: Account, places: Places, timer: TimerModel, settings: SettingsModel, themes: AppThemeStore, phone: ThisPhone, now: () -> LocalDateTime, signOut: () -> Unit) {
    val wide = LocalWindowInfo.current.containerDpSize.width >= Wide
    val bars = WindowInsets.systemBars.union(WindowInsets.displayCutout).asPaddingValues()
    val direction = LocalLayoutDirection.current
    val start = bars.calculateStartPadding(direction)
    val end = bars.calculateEndPadding(direction)
    val counts = LocalCounts.current
    CountScreen(screenOf(places.stack(places.tab).last(), places.discovering, places.social))
    // Your books and all that changes them, for every page.
    val shelf = viewModel(account) { ShelfModel(backend, copies, account.userId) }
    val you = viewModel(account) { YouModel(backend, copies, account.userId) }
    val profile = viewModel(account) { ProfileModel(backend, settings, timer.notes, saved = you::saw) }
    // What you typed there comes back after Android closed the app.
    rememberSaveable(saver = Saver({ it.kept() }, { kept -> profile.also { it.back(kept) } })) { profile }
    val finish = viewModel(account) { FinishStyle(backend, copies, account.userId, timer.notes) }
    val actions = viewModel(account) { BookActions(backend, shelf, timer.notes, style = finish::now, timed = timer::logged, counts = counts) }
    val tags = viewModel(account) { TagStore(backend, copies, account.userId, actions.notes) }
    val fixes = viewModel(account) { StreakFixModel(backend, shelf, actions.notes) }
    val mine = viewModel(account) { MyShelves(backend, shelf.books, { shelf.refresh() }, copies, account.userId, actions.notes) }
    val goals = viewModel(account) { Goals(backend, shelf, mine, actions.notes) }
    val context = LocalContext.current
    val studio = viewModel(account) { PictureStudio(backend, PictureFiles(context), copies, account.userId) }
    val stacks = viewModel(account) { StackStore(backend, shelf, actions, copies, account.userId, actions.notes) }
    val dress = viewModel(account) { ThemeModel(backend, themes, account.userId, actions.notes) }
    val yours = viewModel(account) { AccountModel(backend, actions.notes, counts) }
    val instant = { now().atZone(ZoneId.systemDefault()).toInstant() }
    val news = viewModel(account) { NewsModel(backend, phone, instant) }
    val friends = viewModel(account) { FriendStore(backend, copies, account.userId, actions.notes, counts, instant) }
    val waiting = viewModel(account) { NotificationStore(backend, friends, copies, account.userId, actions.notes, instant) }
    val activity = viewModel(account) { ActivityStore(backend, friends, copies, account.userId, actions.notes, now = instant) }
    val chats = viewModel(account) { ChatsStore(backend, friends, copies, account.userId, actions.notes) { waiting.load(force = true) } }
    val photos = viewModel(account) { AuthorPhotos(backend) }
    val covers = settings.now.collectAsStateWithLifecycle().value?.profile?.filterProfanity ?: true
    val here = places.stack(places.tab).last()
    val username = you.me.collectAsStateWithLifecycle().value?.username
    LaunchedEffect(here, username) { if (username != null && here == PersonKey(username)) places.mine(username) }
    val atStart = viewModel(account) { AtTheStart(backend, copies, account.userId) }
    val newer = viewModel(account) { UpdateModel(backend, phone) }
    val update by newer.ready.collectAsStateWithLifecycle()
    val get = { update?.let { if (!context.openLink(it.url)) actions.notes.show(NO_BROWSER) } ?: Unit }
    val loans = viewModel(account) { LendingStore(backend, friends, actions.notes, merge(shelf.savedChanges, shelf.savedPrivates), { shelf.refresh() }, instant) }
    val library = viewModel(account) { LibraryModel(backend, shelf, tags, mine.all, stacks.names, copies, account.userId, loans = loans.mine) { now().toLocalDate().toString() } }
    val people = remember(places, library) { PeopleDoors(
        // Your own page is a tab.
        person = { if (it == you.me.value?.username) places.select(Tab.You) else places.open(PersonKey(it)) },
        book = { places.open(BookKey(it)) }, people = { places.open(PeopleKey(it)) }, review = { copy, shown -> places.open(ReviewKey(copy, shown)) }, guestbook = { places.land(it, Panel.Guestbook) },
        trophy = { of, key -> places.open(TrophiesKey(of?.takeIf { it.id != account.userId }?.let { NumbersReader(it.id, Words.firstName(it.displayName)) }, key)) },
        buddyRead = { places.open(BuddyReadKey(it)) },
        lending = LendingDoors(shelf = { places.open(LendingKey) }, copy = { places.open(BorrowKey(it)) }, yours = {
            library.openLending()
            places.tagged()
        }, library = places::tagged),
        shelf = { id, atReplies -> places.open(ShelfKey(id, atReplies)) }, messages = MessageDoors(places::chat) { places.writeTo(it, chats.of(it.id)) },
    ) }
    val toNews = remember(places, library) { { place: AppPlace ->
        when (place) {
            AppPlace.Lending -> people.lending.yours()
            AppPlace.Reports -> if (!context.openInBrowser("${BuildConfig.WEBSITE}/reports".toUri())) actions.notes.show(NO_BROWSER)
            else -> places.open(place, you.me.value?.username)
        }
    } }
    LaunchedEffect(places.tapped) {
        val (kind, path) = places.tapped ?: return@LaunchedEffect
        places.answered()
        // Somewhere this version doesn't know, or nowhere: it's in the list all the same.
        AppPlace.ofAlert(kind, path)?.let(toNews) ?: places.open(NotificationsKey)
    }
    fun personDoors(stack: (StackRef?, BookKind?, Layout) -> Unit) = PersonDoors(
        book = { places.open(BookKey(it)) }, stack, numbers = { places.open(NumbersKey(it)) },
        finished = { reader, scope -> places.open(NumbersBooksKey(scope, NumbersChart.ALL, reader = reader)) }, author = { places.open(AuthorKey(it)) }, trophies = { places.open(TrophiesKey(it)) }, people.person, club = { places.open(ClubKey(it)) }, shelf = { places.open(ShelfKey(it)) }, message = people.messages.write,
    )
    // What was searched for and picked there comes back after Android closed the app.
    rememberSaveable(saver = Saver({ it.left() }, { left -> library.also { it.back(left) } })) { library }
    // Your tags, your own shelves and your stacks' names come with your books.
    LaunchedEffect(shelf, tags) { shelf.loads.collect { if (it > 0) tags.load() } }
    LaunchedEffect(shelf, mine) { shelf.loads.collect { if (it > 0) mine.load() } }
    LaunchedEffect(shelf, stacks) { shelf.loads.collect { if (it > 0) stacks.load() } }
    val drops = viewModel(account) { Drops(library, shelf, mine, stacks, actions) }
    val spines = viewModel(account) { SpineColors(backend, shelf.books, copies, account.userId) }
    val looks = viewModel(account) { ShelfLooks(backend, copies, account.userId, actions.notes) }
    val look by looks.look.collectAsStateWithLifecycle()
    LaunchedEffect(shelf, looks) { shelf.loads.collect { if (it > 0) looks.load() } }
    val pictured = viewModel(account) {
        val app = context.applicationContext
        PictureChooser(account.userId, actions.notes, { backend.myPage().bookplate }, MyPicture(backend, { PictureFile.png(app, it) }, { PictureFile.png(app, it) }) { url, file ->
            // It's here already, so it needn't be loaded to be shown.
            if (url != null && file != null) keepPicture(app, url, file.bytes)
            settings.pictured(url)
            you.pictured(url)
        })
    }
    val picture = pictured.mine
    val your = viewModel(account) { YourPage(backend, actions.notes, picture) }
    val favorites = viewModel(account, "favorites") { SearchModel(backend, copies, account.userId) }
    val trophies = viewModel(account) { Trophies(backend, actions.notes, instant) }
    val trophyMoves = remember(account) { TrophyMoves(trophies, looks, actions.notes::show) }
    // What the books say counts too: a book that was added, or a change made by another page.
    LaunchedEffect(trophies) { merge(shelf.savedChanges, mine.savedChanges).collect { trophies.check() } }
    val parts = remember(account) { PageParts(your, dress, looks, shelf, mine, favorites, backend::addToCatalog, actions.notes, instant) }
    // The app can glow with the first of your Top 8.
    LaunchedEffect(your) { your.page.mapNotNull { it?.top }.distinctUntilChanged().drop(1).collect { themes.refresh(account.userId) } }
    // Settings is behind Make it yours, and saves all of your genres when you change one there.
    LaunchedEffect(your) { your.page.mapNotNull { it?.genres }.distinctUntilChanged().drop(1).collect { settings.saw(ProfileChanges(genres = it)) } }
    val home = viewModel(account) { HomeCards(backend, copies, account.userId, actions.notes) }
    LaunchedEffect(shelf, home) { shelf.loads.collect { if (it > 0) home.load() } }
    val race = viewModel(account) { CardClubs(backend, account.userId) }
    val almost = viewModel(account) { AlmostThere(backend, copies, account.userId) }
    // What you read brings you closer to one, and what you earned you aren't close to anymore.
    LaunchedEffect(shelf, almost) { merge(shelf.loads.filter { it > 0 }, shelf.savedChanges, trophies.changed.drop(1)).conflate().collect { almost.load() } }
    val palettes by spines.palettes.collectAsStateWithLifecycle()
    val adding = viewModel(account) { Adding(backend, shelf, actions, counts) }
    val league = viewModel(account) { LeagueStore(backend, friends, account.userId, actions.notes, now = instant) }
    val between = viewModel(account) { NotesStore(backend, friends, actions.notes, shelf.savedChanges, instant) }
    val buddies = viewModel(account) { BuddyStore(backend, friends, account.userId, actions.notes, shelf.savedChanges, instant) }
    LaunchedEffect(shelf, loans) { shelf.loads.collect { if (it > 0) loans.load() } }
    val seenBy = settings.now.collectAsStateWithLifecycle().value?.let { WhoSees.of(it.settings.shelfVisibility) }
    val onlyMe = seenBy == WhoSees.OnlyMe
    val lending = remember(loans, onlyMe, now) { LendingHere(loans, onlyMe) { now().toLocalDate().toString() } }
    val clubs = viewModel(account) { ClubStore(backend, copies, account.userId, actions.notes, counts) }
    // News came in about something the pages show: an answer to a request, a club's new member, a duel that ended.
    LaunchedEffect(waiting) {
        waiting.grown.collect { more ->
            if (more.friends > 0) launch { friends.load(force = true) }
            if (more.clubs.isNotEmpty()) launch { clubs.load(force = true) }
            if (more.unread > 0) trophies.check()
        }
    }
    // The cheers on Home and the news of them are put away together.
    LaunchedEffect(waiting) { snapshotFlow { places.tab }.drop(1).collect { waiting.load() } }
    LaunchedEffect(waiting) { waiting.cheersRead.collect { activity.loadHome() } }
    val alerts = LocalAlerts.current
    LaunchedEffect(waiting, alerts) { if (alerts != null) waiting.now.takesDown(alerts) }
    LaunchedEffect(waiting) { activity.cheersPutAway.collect { waiting.cheersCleared() } }
    /** One for each club, so what's changed on one of its pages is on the others. */
    @Composable
    fun clubOf(id: String) = viewModel(account, key = "club $id") { ClubModel(backend, clubs, copies, account.userId, id, { friends.lists.value?.blocked.orEmpty().mapTo(HashSet()) { it.id } }, chats.changed) }
    @Composable
    fun readsOf(id: String) = clubOf(id).let { club -> viewModel(account, key = "reads of $id") { ClubReads(backend, clubs, club, id, actions.notes) { now().toLocalDate().toString() } } }
    @Composable
    fun meetingsOf(id: String) = clubOf(id).let { club -> viewModel(account, key = "meetings of $id") { MeetingsModel(backend, club, clubs, friends, id, account.userId, actions.notes, instant) } }
    @Composable
    fun pollsOf(id: String) = clubOf(id).let { club -> viewModel(account, key = "polls of $id") { PollsModel(backend, club, friends, id, account.userId, actions.notes, instant) } }
    @Composable
    fun voteOf(id: String) = clubOf(id).let { club -> viewModel(account, key = "vote of $id") { VoteModel(backend, club, friends, copies, id, account.userId, actions.notes) } }
    @Composable
    fun showingOf(id: String) = clubOf(id).let { club -> viewModel(account, key = "showing of $id") { ShowingModel(backend, club, id) } }
    @Composable
    fun libraryOf(id: String) = clubOf(id).let { club -> viewModel(account, key = "library of $id") { ClubLibraryModel(backend, club, friends, id, account.userId, actions.notes) } }
    @Composable
    fun goalOf(id: String, year: Int? = null) = clubOf(id).let { club -> viewModel(account, key = "goal of $id${year?.let { " in $it" }.orEmpty()}") { ClubGoalModel(backend, club, friends, id, year, actions.notes, instant) } }
    @Composable
    fun careOf(id: String) = clubOf(id).let { club -> viewModel(account, key = "care of $id") { ClubCare(backend, clubs, club, id, account.userId, actions.notes) } }
    /** What was written there and isn't sent stays, whichever page it's opened from. */
    @Composable
    fun chatOf(id: String) = viewModel(account, key = "chat $id") { ChatModel(backend, copies, account.userId, friends, actions.notes, id, chats::told) }
    /** The club you're inviting people to. */
    var inviting by rememberSaveable { mutableStateOf<String?>(null) }
    /** The club you're choosing a book for, and whether it's the one it reads now. */
    var choosing by rememberSaveable { mutableStateOf<Pair<String, Boolean>?>(null) }
    /** The club you're adding books to that it read before. */
    var adds by rememberSaveable { mutableStateOf<String?>(null) }
    /** The club whose card you're sharing. */
    var carding by rememberSaveable { mutableStateOf<String?>(null) }
    /** You're challenging a friend: this one, or "" for whoever you pick. */
    var challenging by rememberSaveable { mutableStateOf<String?>(null) }
    /** The book you're sharing with friends. */
    var sharing by rememberSaveable(stateSaver = keptAsText<SharedBook?>()) { mutableStateOf(null) }
    /** The one whose room you're decorating. */
    var decorating by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(clubs, places) { clubs.gone.collect {
        val asking = it.id in listOf(inviting, choosing?.first, adds, carding, decorating)
        if (it.id == inviting) inviting = null
        if (it.id == choosing?.first) choosing = null
        if (it.id == adds) adds = null
        if (it.id == carding) carding = null
        if (it.id == decorating) decorating = null
        if (places.leaveClub(it.id) || asking) actions.notes.show(it.words)
        // Its chat isn't yours anymore either.
        launch { chats.load() }
    } }
    var starting by rememberSaveable { mutableStateOf(false) }
    val clubDoors = remember(places, adding) {
        ClubDoors(
            club = { places.open(ClubKey(it)) }, people = { places.open(ClubPeopleKey(it)) }, book = { places.open(BookKey(it)) }, person = people.person, all = places::clubs, start = { starting = true }, join = places::join, invite = { inviting = it }, settings = { places.open(ClubSettingsKey(it)) }, reports = { places.open(ClubReportsKey(it)) },
            books = { places.open(ClubBooksKey(it)) }, choose = { club, now -> choosing = club to now }, past = { adds = it }, talk = { club, book -> places.open(DiscussionKey(club, book)) },
            wishlists = { places.open(WishlistsKey(it)) }, polls = { places.open(PollsKey(it)) }, vote = { places.open(VoteKey(it)) }, library = { places.open(LibraryKey(it)) }, goal = { places.open(ClubGoalKey(it)) }, decorate = { decorating = it }, card = { carding = it }, switches = { places.open(ClubSettingsKey(it, atSwitches = true)) }, chat = places::clubChat, meetings = { places.open(ClubMeetingsKey(it)) }, meeting = { club, meeting -> places.open(MeetingKey(club, meeting)) },
            read = { adding.add(FoundBook(it.title, authors = it.authors, coverUrl = it.coverUrl, bookId = it.id), "reading", tell = true) },
        )
    }
    val dismissals = viewModel(account) { Dismissals(backend, actions.notes) }
    val tastes = viewModel(account) { Tastes(backend, actions.notes) }
    val openVotes = viewModel(account) { OpenVotes(backend, adding, account.userId, actions.notes) }
    val suggestions = remember(account) { SuggestionParts(shelf, adding, dismissals, tastes, SeenSuggestions(copies, account.userId), actions.notes, openVotes) }
    @Composable
    fun wishlistsOf(id: String) = clubOf(id).let { club -> viewModel(account, key = "wishlists of $id") { WishlistsModel(backend, club, friends, id, account.userId, suggestions, mine) } }
    val discover = viewModel(account) { DiscoverModel(backend, suggestions) }
    val vote = viewModel(account) { PickVoteModel(backend, actions.notes) }
    val numbers = viewModel(account) { NumbersModel(backend) }
    val nextRead = viewModel(account) { NextReadModel(backend, suggestions) }
    val gettingStarted = viewModel(account) { GettingStarted(backend, friends, clubs, copies, account.userId, actions.notes) }
    val importing = viewModel(account) { ImportModel(backend, shelf, actions.notes) }
    val suggested = SuggestionDoors(book = { places.open(BookKey(it)) }, like = { places.open(MoreLikeKey(it)) }, find = places::find, awards = { places.open(AwardsKey) })
    val filler = viewModel(account, "add books") { SearchModel(backend, copies, account.userId) }
    val clubFinder = viewModel(account, "choose a club's book") { SearchModel(backend, copies, account.userId) }
    val voteFinder = viewModel(account, "nominate a book") { SearchModel(backend, copies, account.userId) }
    val shelfFinder = viewModel(account, "a shelf's book") { SearchModel(backend, copies, account.userId) }
    val search = viewModel(account) { SearchModel(backend, copies, account.userId) }
    // They're on the account, so they may have changed elsewhere whenever the app comes back.
    val life = LocalLifecycleOwner.current
    LaunchedEffect(timer, life) {
        // Your theme was asked for as you came in.
        var back = false
        life.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            launch { timer.refresh() }
            launch { finish.load() }
            launch { news.look() }
            launch { atStart.look() }
            launch { newer.look() }
            // That also says that you're here.
            launch { waiting.load() }
            if (alerts != null) launch { alerts.news.collect { waiting.load(force = true) } }
            trophies.cameBack()
            if (back) launch { themes.refresh(account.userId) }
            back = true
            settings.load()
            you.load()
        }
    }
    // Make it yours is open, because somebody asked for it or by itself.
    var making by rememberSaveable { mutableStateOf<Making?>(null) }
    val makeItYours = { making = Making.Asked }
    val timed by timer.now.collectAsStateWithLifecycle()
    var stopped by rememberSaveable { mutableStateOf<Stopped?>(null) }
    // Your theme's sheet is open: at its top, or at its book.
    var dressing by rememberSaveable { mutableStateOf<Dressing?>(null) }
    var stepping by rememberSaveable { mutableStateOf<PageStep?>(null) }
    /** An issue that was found by its number. */
    var comic by rememberSaveable(stateSaver = IssueSaver) { mutableStateOf(null) }

    val foot = bars.calculateBottomPadding() + if (wide) 0.dp else BarHeight + 6.dp
    // The timer's height grows with the text.
    val density = LocalDensity.current
    var timerHeight by remember { mutableStateOf(0.dp) }
    val books by library.view.collectAsStateWithLifecycle()
    val badges = waiting.now.collectAsStateWithLifecycle().value.badges
    val bell = remember(badges.unread, places) { Bell(badges.unread) { places.open(NotificationsKey) } }
    val spineOut = books?.layout == Layout.Spines
    LaunchedEffect(shelf, spines, spineOut) { if (spineOut) shelf.loads.collect { if (it > 0) spines.find() } }
    val picking = books?.picked != null && places.tab == Tab.Library && !places.discovering && places.stack(Tab.Library).size == 1
    val several = rememberSeveral(account, books?.picked != null, actions.notes)
    var pickHeight by remember { mutableStateOf(0.dp) }
    val timerFoot = foot + if (timed == null) 0.dp else timerHeight + 10.dp
    val room = PaddingValues(
        start = start + if (wide) 14.dp + RailWidth + 20.dp else 20.dp,
        top = bars.calculateTopPadding(),
        end = end + if (wide) 28.dp else 20.dp,
        bottom = timerFoot + if (picking) pickHeight + 10.dp else 0.dp,
    )
    // A chat has the foot to itself, and what it has there grows as you write.
    val footed = (here as? OpenedPage)?.footed == true
    val footRoom = PaddingValues(start = room.calculateStartPadding(direction), top = room.calculateTopPadding(), end = room.calculateEndPadding(direction), bottom = bars.calculateBottomPadding() + 4.dp)
    var pageFoot by remember { mutableStateOf(0.dp) }
    @Composable
    fun Footed(page: @Composable () -> Unit) = CompositionLocalProvider(LocalPageRoom provides footRoom, LocalPageFoot provides { pageFoot = it }, content = page)
    val chatDoors = remember(places, toNews) {
        ChatDoors(people.person, club = { places.open(ClubKey(it)) }, people.book, toNews, link = { address ->
            val ours = WebLink.of(address)
            if (ours != null) places.open(AppPlace.Linked(ours)) else if (!context.openInBrowser(address.toUri())) actions.notes.show(NO_BROWSER)
        }, settings = { places.open(PrivacyKey) })
    }
    val lit = rememberCurrentReads(shelf.books.collectAsStateWithLifecycle().value)
    Box(Modifier.page(lit.takeIf { places.tab == Tab.Home || places.tab == Tab.Library })) {
        CompositionLocalProvider(LocalPageRoom provides room, LocalShelfLook provides look, LocalSettingsDoor provides { places.open(SettingsKey) }, LocalBell provides bell) {
            BookMenus(shelf, mine, stacks, adding, actions, timer, backend::chapters, { sharing = it }, lending, account) { Pages(account, places, first = { tab ->
                when (tab) {
                    Tab.Home -> HomeScreen(
                        shelf, you.me.collectAsStateWithLifecycle().value, home, actions, backend::chapters, gettingStarted, goals, places::find, { places.open(ImportKey) }, { places.open(StatsKey) }, { places.open(GoalsKey) }, HomeFriends(activity, people, places::cheers, league, { places.open(LeagueKey(lastWeek = true)) }, instant), ClubsHere(clubs, shelf, clubDoors), race, almost, { places.open(TrophiesKey(opensOn = it)) }, places.toTop, now,
                        notice = newer.onHome.collectAsStateWithLifecycle().value?.let { { modifier -> UpdateCard(it, get, newer::notNow, modifier) } },
                        next = { NextReadCard(nextRead, suggested, places::discover, { places.open(PickVoteKey) }, it) },
                        whatsNew = remember(waiting, covers, toNews) { NewsHere(waiting, covers, toNews) { places.open(NotificationsKey) } },
                    ) { places.open(BookKey(it)) }
                    Tab.Library -> {
                        LaunchedEffect(importing) { importing.look() }
                        LibraryScreen(
                            shelf, library, mine, looks, adding, places.discovering, places::turn, places::find, { places.open(ImportKey) }, importing.state.collectAsStateWithLifecycle().value.overview.checks.size, places.toTop,
                            fill = { id, say, close -> FillShelf(id, shelf, mine, adding, filler, say, close) },
                            discover = { list, head -> DiscoverPage(discover, suggested, null, list, head, vote) { places.open(PickVoteKey) } },
                            stack = { ref, among -> places.open(stackOf(ref, among)) },
                            drops = drops, palettes = palettes, page = { places.open(ShelfKey(it)) },
                        ) { places.open(BookKey(it)) }
                    }
                    Tab.Social -> {
                        if (places.social == SocialPart.Friends) SeenHere(waiting, Seen.Friends, friends.lists.collectAsStateWithLifecycle().value != null && friends.trouble.collectAsStateWithLifecycle().value == null)
                        SocialPage(places.social, places::turn, activity, friends, people, covers, ClubsHere(clubs, shelf, clubDoors), league, { places.open(LeagueKey()) }, between, buddies, loans, adding, chats, places.toTop, instant, places.cheering, places::cheered, badges)
                    }
                    Tab.Search -> SearchScreen(
                        search, shelf, adding, actions.notes,
                        SearchDoors(book = { places.open(BookKey(it)) }, author = { places.open(AuthorKey(it)) }, series = { places.open(BookSeriesKey(it.name, it.author)) }, comic = { places.open(SeriesKey(it)) }, issue = { comic = it }, place = {
                            when (it) {
                                SearchPlace.Settings -> places.open(SettingsKey)
                                SearchPlace.Theme -> dressing = Dressing.Top
                                SearchPlace.MakeItYours -> makeItYours()
                                SearchPlace.Discover -> places.discover()
                                SearchPlace.Awards -> places.open(AwardsKey)
                                SearchPlace.Import -> places.open(ImportKey)
                                SearchPlace.Messages -> places.messages()
                                SearchPlace.Notifications -> places.open(NotificationsKey)
                                SearchPlace.News -> places.open(NewsKey)
                                SearchPlace.StartClub -> starting = true
                                SearchPlace.Stats -> places.open(StatsKey)
                                SearchPlace.Goals -> places.open(GoalsKey)
                                SearchPlace.ClubGoals -> places.open(ClubGoalsKey)
                                SearchPlace.Numbers -> places.open(NumbersKey())
                            }
                        }, club = { places.open(ClubKey(it)) }),
                        friends, people, clubs, you.me.collectAsStateWithLifecycle().value?.username, places.toTop, places.finding, places::found,
                    )
                    Tab.You -> YouPage(you, account.email) { own ->
                        val model = viewModel(key = "person $own") { PersonModel(backend, friends, copies, account.userId, own, clock = instant) }
                        // What's read off your books is asked for once the database has a change to them.
                        LaunchedEffect(model) { merge(shelf.savedChanges, mine.savedChanges, your.saved.drop(1), picture.saved.drop(1), dress.saved.drop(1), looks.wholes.drop(1), trophies.changed.drop(1)).conflate().collect { model.load() } }
                        PersonPage(
                            model, friends, photos, viewModel(key = "quotes $own") { QuotesOnPage(backend, shelf, actions.notes) }, studio,
                            personDoors { stack, among, layout -> places.open(if (stack == null) TheirStackKey(own, null, among, layout) else stackOf(stack, among)) },
                            covers, rememberYours(shelf), leave = {},
                            OwnPage(
                                worn = themes.shown.collectAsStateWithLifecycle().value.theme != null, places.toTop, again = { you.load().join() },
                                privacy = { places.open(PrivacyKey) }, goals = { places.open(GoalsKey) }, stats = { places.open(StatsKey) },
                                themeBook = { dressing = Dressing.Book }, trophyMoves, open = { PublicPagePanel(settings) }, change = { if (it == null) places.open(CustomizeKey) else stepping = it },
                            ),
                            land = places.landing?.takeIf { it.username == own }?.panel, landed = places::landed,
                            back = null,
                        )
                    }
                }
            }) { opened ->
                when (opened) {
                    is BookKey -> BookPage(viewModel { BookModel(backend, shelf, opened.bookId, notes = actions.notes) }, actions, adding, timer, tags, goals, studio, BookCrowd(activity, friends, people, covers, clubs, clubDoors, you.me, between, buddies, lending, { sharing = it }, instant), places::open, openTag = {
                        library.openTag(it)
                        places.tagged()
                    }, back = { places.back() }, leave = { places.leave(opened.bookId) }) { like ->
                        MoreLikeThis(viewModel(key = "alike") { MoreLikeModel(backend, suggestions, like) }, suggested)
                    }
                    is ChaptersKey -> ChaptersPage(viewModel { ChaptersModel(backend, shelf, opened.bookId) }, actions) { places.back() }
                    is DiscoverKey -> DiscoverPage(viewModel { DiscoverModel(backend, suggestions, opened.genre) }, suggested, { places.back() }, votes = vote) { places.open(PickVoteKey) }
                    ImportKey -> ImportPage(importing) { places.back() }
                    StatsKey -> StatsPage(shelf, fixes, viewModel { StatsExtras(backend) }, StatsDoors({ places.open(HistoryKey(it)) }, { places.open(BookKey(it)) }, { places.open(NumbersKey()) }, { places.open(GoalsKey) }), studio, viewModel { MonthWrapModel(backend) }) { places.back() }
                    SettingsKey, PrivacyKey -> SettingsPage(settings, profile, pictured, finish, yours, themes.shown.collectAsStateWithLifecycle().value.let { ThemeChoices.name(it.look.theme, it.theme) }, { now().toLocalDate() }, SettingsDoors(places::open, signOut, get, makeItYours) { dressing = Dressing.Top }, league, update, atPrivacy = opened == PrivacyKey) { places.back() }
                    CustomizeKey -> CustomizePage(parts, { stepping = it }) { places.back() }
                    NewsKey -> WhatsNewPage(news, { places.newsDoor(it, makeItYours) }) { places.back() }
                    NotificationsKey -> NotificationsPage(waiting, covers, instant, toNews) { places.back() }
                    is ChatKey -> Footed { ChatPage(chatOf(opened.conversation), account.userId, shelf, chatDoors, covers, instant) { places.back() } }
                    is WriteToKey -> Footed { WriteToPage(opened.name, "You can only message friends.", { backend.chatWith(opened.personId) }, { places.found(opened, it) }) { places.back() } }
                    is ClubChatKey -> Footed { WriteToPage(clubs.lists.collectAsStateWithLifecycle().value?.clubs?.find { it.id == opened.clubId }?.name ?: "Chat", "This club's chat is switched off.", { backend.clubChat(opened.clubId)?.id }, { places.found(opened, it) }) { places.back() } }
                    GenresKey -> GenresPage(settings, profile) { places.back() }
                    CreditsKey -> CreditsPage(actions.notes::show) { places.back() }
                    AcknowledgementsKey -> AcknowledgementsPage(actions.notes::show, places::open) { places.back() }
                    AudibleKey -> AudiblePage(actions.notes::show) { places.back() }
                    is NoticeKey -> NoticePage(opened.name, actions.notes::show) { places.back() }
                    GoalsKey -> GoalsPage(shelf, goals, { places.open(BookKey(it)) }) { places.back() }
                    is NumbersKey -> NumbersPage(remember { numbers.of(opened.reader) }, shelf, NumbersDoors(places::open, { places.open(BookKey(it)) }, places::tagged), opened.reader) { places.back() }
                    is NumbersBooksKey -> NumbersBooksPage(opened, remember { numbers.of(opened.reader) }, shelf, { places.open(BookKey(it)) }, { places.open(AuthorKey(it)) }) { places.back() }
                    is TrophiesKey -> TrophiesPage(viewModel { TrophiesModel(backend, opened.reader?.id ?: account.userId) }, opened.reader, opened.opensOn, trophyMoves.takeIf { opened.reader == null }) { places.back() }
                    is HistoryKey -> HistoryPage(viewModel { HistoryModel(backend, shelf, actions, opened.day) }, shelf, { places.open(BookKey(it)) }) { places.back() }
                    PickVoteKey -> PickVotePage(vote, shelf, { places.open(BookKey(it)) }) { places.back() }
                    is MoreLikeKey -> MoreLikePage(viewModel { MoreLikeModel(backend, suggestions, opened.like) }, suggested) { places.back() }
                    is BookSeriesKey -> BookSeriesPage(viewModel { BookSeriesModel(backend, shelf, opened) }, adding, { places.open(BookKey(it)) }, { places.open(AuthorKey(it)) }) { places.back() }
                    is StackKey -> StackPage(opened.stackId, shelf, stacks, books?.layout, books?.bindery, palettes, adding, { places.open(BookKey(it)) }, { places.close(opened) }) { places.back() }
                    is SeriesStackKey -> SeriesStackPage(
                        opened.series, opened.kind, viewModel { SeriesStackModel(backend, shelf, opened.series) }, shelf, actions.notes, books?.layout, books?.bindery, palettes, adding, { places.open(BookKey(it)) }, { places.close(opened) },
                    ) { places.back() }
                    is SeriesKey -> SeriesPage(viewModel { SeriesModel(backend, opened.series) }, adding, actions.notes) { places.back() }
                    AwardsKey -> AwardsPage(viewModel { AwardsModel(backend) }, { slug, name -> places.open(AwardKey(slug, name)) }) { places.back() }
                    is AwardKey -> AwardPage(viewModel { AwardModel(backend, suggestions, opened.slug, opened.category, opened.decade) }, opened.name, suggested) { places.back() }
                    is PeopleKey -> PeoplePage(friends, viewModel { PeopleModel(backend) }, you.me.collectAsStateWithLifecycle().value?.username, people, opened.find, instant) { places.back() }
                    is PersonKey -> PersonPage(viewModel { PersonModel(backend, friends, copies, account.userId, opened.username, clock = instant) }, friends, photos, viewModel { QuotesOnPage(backend, shelf, actions.notes) }, studio, personDoors { stack, among, layout -> places.open(TheirStackKey(opened.username, stack, among, layout)) }, covers, rememberYours(shelf), leave = {
                        places.leave(it)
                        numbers.forget(it.id)
                    }, land = places.landing?.takeIf { it.username == opened.username }?.panel, landed = places::landed, duel = { challenging = it.id }) { places.back() }
                    is ClubKey -> {
                        val club = clubOf(opened.clubId)
                        SeenHere(waiting, Seen.Club(opened.clubId), club.page.collectAsStateWithLifecycle().value.let { it.club != null && it.old == null })
                        ClubPage(club, readsOf(opened.clubId), meetingsOf(opened.clubId), shelf, account.userId, clubDoors, instant, covers) { places.back() }
                    }
                    is ClubPeopleKey -> ClubPeople(clubOf(opened.clubId), account.userId, clubDoors) { places.back() }
                    is ClubBooksKey -> ClubBooksPage(clubOf(opened.clubId), showingOf(opened.clubId), readsOf(opened.clubId), shelf, studio, account.userId, clubDoors, instant) { places.back() }
                    is DiscussionKey -> {
                        val club = clubOf(opened.clubId)
                        val talk = viewModel(account, key = "talk ${opened.clubBookId}") { DiscussionModel(backend, club, clubs, shelf, friends, opened.clubId, opened.clubBookId, account.userId, actions.notes, counts) }
                        SeenHere(waiting, Seen.Discussion(opened.clubBookId), talk.page.collectAsStateWithLifecycle().value.let { it.talk != null && it.old == null })
                        DiscussionPage(talk, club, shelf, studio, account.userId, covers, clubDoors, { places.open(AuthorKey(it)) }, actions::setSpoilerShield) { places.back() }
                    }
                    is ClubMeetingsKey -> MeetingsPage(meetingsOf(opened.clubId), clubOf(opened.clubId), account.userId, clubDoors) { places.back() }
                    is MeetingKey -> MeetingPage(meetingsOf(opened.clubId), clubOf(opened.clubId), opened.meetingId, account.userId, clubDoors) { places.back() }
                    is WishlistsKey -> WishlistsPage(wishlistsOf(opened.clubId), clubOf(opened.clubId), voteOf(opened.clubId), clubDoors, suggested) { places.back() }
                    is LibraryKey -> LibraryPage(libraryOf(opened.clubId), clubOf(opened.clubId), shelf, account.userId, clubDoors, instant) { places.back() }
                    is VoteKey -> VotePage(voteOf(opened.clubId), clubOf(opened.clubId), showingOf(opened.clubId), readsOf(opened.clubId), shelf, studio, account.userId, clubDoors, remember(account) { Pickers(shelf, voteFinder, adding, backend) }, instant) { places.back() }
                    is BuddyReadKey -> BuddyPage(opened.id, buddies, between, friends, shelf, adding, account.userId, covers, people, { sharing = it }, backend::scheduleSource, instant) { places.back() }
                    LendingKey -> {
                        SeenHere(waiting, Seen.Friends, loans.shelf.collectAsStateWithLifecycle().value.let { it.copies != null && it.old == null })
                        LendingPage(loans, shelf, people, { now().toLocalDate().toString() }, { sharing = it }) { places.back() }
                    }
                    is BorrowKey -> BorrowPage(opened.copyId, loans, shelf, you.me.collectAsStateWithLifecycle().value?.let { Person(account.userId, it.username, it.displayName, it.avatarUrl) }, people, { now().toLocalDate().toString() }) { places.back() }
                    is ClubGoalKey -> ClubGoalPage(goalOf(opened.clubId, opened.year), clubOf(opened.clubId), account.userId, clubDoors) { places.back() }
                    is LeagueKey -> {
                        SeenHere(waiting, Seen.Friends, league.known.collectAsStateWithLifecycle().value.let { it.duels != null && it.duelsOld == null })
                        LeaguePage(league, viewModel { YourQuestsModel(backend, clubs) }, friends, account.userId, LeagueDoors(people.person, people.book, clubDoors.club, challenge = { challenging = "" }), opened.lastWeek, instant) { places.back() }
                    }
                    ClubGoalsKey -> ClubGoalsPage(viewModel { ClubGoalsModel(backend, clubs) }, { places.open(GoalsKey) }, clubDoors, instant, { places.back() }) { id, back -> ClubGoalPage(goalOf(id), clubOf(id), account.userId, clubDoors, back) }
                    is PollsKey -> PollsPage(pollsOf(opened.clubId), clubOf(opened.clubId), account.userId, clubDoors) { places.back() }
                    is ClubSettingsKey -> {
                        ClubSettingsPage(careOf(opened.clubId), account.userId, clubDoors, opened.atSwitches) { places.back() }
                    }
                    is ClubReportsKey -> {
                        val club = clubOf(opened.clubId)
                        ClubReportsPage(viewModel { ClubReports(backend, club, opened.clubId, actions.notes) }, clubDoors) { places.back() }
                    }
                    is ReviewKey -> ReviewPage(viewModel { ReviewModel(backend, activity, friends, opened.copyId) }, activity, opened.shown, covers, people, instant) { places.back() }
                    is ShelfKey -> ShelfPage(
                        viewModel(account, key = "shelf ${opened.id}") { ShelfPageModel(backend, activity, friends, mine, shelf.books, merge(shelf.savedChanges, shelf.savedPrivates, mine.savedChanges), { shelf.refresh() }, actions.notes, opened.id) },
                        activity, mine, seenBy, remember(account) { Pickers(shelf, shelfFinder, adding, backend) }, friends, covers, people, opened.atReplies, instant,
                    ) { places.back() }
                    is TheirStackKey -> TheirStackPage(opened, viewModel { PersonModel(backend, friends, copies, account.userId, opened.username, clock = instant) }, rememberYours(shelf), { places.open(BookKey(it)) }) { places.back() }
                    is AuthorKey -> AuthorScreen(viewModel { AuthorModel(backend, shelf, opened) }, adding, { places.open(BookKey(it)) }) { places.back() }
                }
            } }
        }
        if (wide) {
            TabRail(places.tab, places::select, badges.social, Modifier.align(Alignment.CenterStart).fillMaxHeight().padding(bars).padding(start = 14.dp, top = 4.dp, bottom = 4.dp))
        } else if (!footed) {
            TabBar(places.tab, places::select, badges.social, Modifier.align(Alignment.BottomCenter).padding(start = start + 16.dp, end = end + 16.dp, bottom = bars.calculateBottomPadding() + 6.dp))
        }
        // Both over the middle of the page.
        val middle = Modifier.align(Alignment.BottomCenter).padding(start = room.calculateStartPadding(direction), end = room.calculateEndPadding(direction))
        if (!footed) TimerBar(timer, { id, minutes -> stopped = Stopped(id, minutes) }, middle.padding(bottom = foot + 10.dp).onSizeChanged { timerHeight = with(density) { it.height.toDp() } })
        if (picking) {
            CompositionLocalProvider(LocalViewModelStoreOwner provides account) {
                SelectionBar(library, shelf, mine, stacks, actions, several, middle.padding(bottom = timerFoot + 10.dp).widthIn(max = 640.dp).onSizeChanged { pickHeight = with(density) { it.height.toDp() } })
            }
        }
        NotePill(actions.notes, middle.padding(bottom = (if (footed) maxOf(pageFoot, footRoom.calculateBottomPadding()) else room.calculateBottomPadding()) + 12.dp).widthIn(max = 480.dp))
        FinishOverlay(actions.notes, finish.buzzes.collectAsStateWithLifecycle().value)
    }
    comic?.let { CompositionLocalProvider(LocalViewModelStoreOwner provides account) { ComicSheet(it, adding, actions.notes) { comic = null } } }
    if (starting) CompositionLocalProvider(LocalViewModelStoreOwner provides account) { StartClubSheet(clubs, actions.notes, clubDoors.club) { starting = false } }
    inviting?.let { club -> CompositionLocalProvider(LocalViewModelStoreOwner provides account) { InvitePeopleSheet(viewModel(key = "invite to $club") { ClubInvites(backend, club, actions.notes, { clubs.runs(club) }, instant) }, clubs) { inviting = null } } }
    choosing?.let { (club, now) ->
        CompositionLocalProvider(LocalViewModelStoreOwner provides account) {
            ChooseClubBookSheet(club, now, clubOf(club), readsOf(club), remember(account) { Pickers(shelf, clubFinder, adding, backend) }) { choosing = null }
        }
    }
    adds?.let { club ->
        CompositionLocalProvider(LocalViewModelStoreOwner provides account) {
            PastBooksSheet(club, clubOf(club), readsOf(club), remember(account) { Pickers(shelf, clubFinder, adding, backend) }, now().toLocalDate().toString()) { adds = null }
        }
    }
    decorating?.let { club -> CompositionLocalProvider(LocalViewModelStoreOwner provides account) { DecorateSheet(careOf(club), looks) { decorating = null } } }
    sharing?.let { book ->
        CompositionLocalProvider(LocalViewModelStoreOwner provides account) {
            ShareWithFriendsSheet(book, between, buddies, friends, {
                sharing = null
                places.open(PeopleKey(find = true))
            }, people.buddyRead, { now().toLocalDate().toString() }) { sharing = null }
        }
    }
    challenging?.let { friend -> CompositionLocalProvider(LocalViewModelStoreOwner provides account) { ChallengeSheet(league, friends, shelf, friend.ifEmpty { null }) { challenging = null } } }
    carding?.let { club -> CompositionLocalProvider(LocalViewModelStoreOwner provides account) { ClubCardSheet(clubOf(club), studio, { inviting = it }) { carding = null } } }
    places.joining?.let { CompositionLocalProvider(LocalViewModelStoreOwner provides account) { JoinClubSheet(backend, clubs, actions.notes, it, places::openClub, { code, book -> places.peek(code, BookKey(book)) }, places::joined) } }
    stepping?.let { CompositionLocalProvider(LocalViewModelStoreOwner provides account) { PageSteps(it, parts) { stepping = null } } }
    dressing?.let { CompositionLocalProvider(LocalViewModelStoreOwner provides account) { ThemeSheet(dress, shelf, looks, actions.notes, atBook = it == Dressing.Book) { dressing = null } } }
    making?.let { how ->
        LaunchedEffect(atStart) { atStart.opened() }
        CompositionLocalProvider(LocalViewModelStoreOwner provides account) {
            val model = viewModel { MakeItYours(your, dress, looks) }
            val all = remember(account) { MakingParts(parts, library, home, finish, pictured, you.me) { now().toLocalDate() } }
            MakeItYoursSheet(model, all, byItself = how == Making.ByItself) { making = null }
        }
    }
    stopped?.let { (id, minutes) ->
        CompositionLocalProvider(LocalViewModelStoreOwner provides account) { StoppedLog(id, minutes, shelf, actions, backend::chapters) { stopped = null } }
    }
    if (newer.tooOld.collectAsStateWithLifecycle().value) TooOldPage(get, newer::later) else {
        TrophyTeller(trophies, actions.notes)
        val opens by atStart.opens.collectAsStateWithLifecycle()
        if (opens == Start.Walkthrough) {
            val quiet by rememberUpdatedState(LocalWindowInfo.current.isWindowFocused && WindowInsets.ime.getBottom(LocalDensity.current) == 0)
            LaunchedEffect(atStart) {
                // The keyboard of the sign-in is still sliding away.
                val free = withTimeoutOrNull(1_000) { snapshotFlow { quiet }.first { it } } != null
                if (free && !places.led && places.stack(places.tab).size == 1) making = Making.ByItself else atStart.pass()
            }
        }
        NewsTeller(news, opens == Start.News) { places.newsDoor(it, makeItYours) }
    }
}

/** The page of one of your own stacks. */
private fun stackOf(stack: StackRef, among: BookKind?): OpenedPage = when (stack) {
    is StackRef.Own -> StackKey(stack.id)
    is StackRef.OfSeries -> SeriesStackKey(stack.key, among)
}

/** How Make it yours came to be open. */
private enum class Making { Asked, ByItself }

/** Where Theme and colors opens. */
private enum class Dressing { Top, Book }

/** The timer was stopped, and its [minutes] wait to be logged. */
private data class Stopped(val shelfId: String, val minutes: Int?) : Serializable

/**
 * The open tab's pages lie on the first one of the tab Back leads to: Home's, or the Library's from
 * a search it asked for. So a swipe back shows that one under the page before it's let go. What a
 * page knows stays with it until it's closed, also while another tab is open.
 */
@Composable
private fun Pages(account: Account, places: Places, first: @Composable (Tab) -> Unit, opened: @Composable (OpenedPage) -> Unit) {
    val pages = Tab.entries.associateWith { tab ->
        rememberDecoratedNavEntries(places.stack(tab), listOf(rememberSaveableStateHolderNavEntryDecorator(), rememberViewModelStoreNavEntryDecorator(account))) { key ->
            // The same book can be open on two tabs, each a page of its own.
            val name = OnTab(tab.name, key.toString(), key is WriteToKey)
            when (key) {
                is FirstPage -> NavEntry(key, name, moves) { first(key.tab) }
                is OpenedPage -> NavEntry(key, name, moves) { opened(key) }
                else -> error("No page for $key")
            }
        }
    }
    val open = pages.getValue(places.tab)
    NavDisplay<NavKey>(if (places.tab == Tab.Home) open else pages.getValue(places.under).take(1) + open, onBack = { places.back() })
}

/** What a page is known by. */
private data class OnTab(val tab: String, val page: String, /** Another page takes its place. */ val passing: Boolean = false) : Serializable

private typealias Move = AnimatedContentTransitionScope<Scene<*>>

/**
 * From tab to tab one page fades into the other. Nothing slides, because neither lies behind the
 * other. A page opened on a tab slides over it, and away again.
 */
private val moves: Map<String, Any> = run {
    fun Move.sameTab(): Boolean = (initialState.entries.last().contentKey as? OnTab)?.tab == (targetState.entries.last().contentKey as? OnTab)?.tab
    val fade = ContentTransform(fadeIn(tween(150)), fadeOut(tween(150)))
    val away: Move.() -> ContentTransform = {
        if (!sameTab()) fade
        else ContentTransform(slideIntoContainer(SlideDirection.End, tween(300)) { it / 4 }, slideOutOfContainer(SlideDirection.End, tween(300)))
    }
    NavDisplay.transitionSpec {
        if (!sameTab() || (initialState.entries.last().contentKey as? OnTab)?.passing == true) fade
        else ContentTransform(slideIntoContainer(SlideDirection.Start, tween(300)), slideOutOfContainer(SlideDirection.Start, tween(300)) { it / 4 }, targetContentZIndex = 1f)
    } + NavDisplay.popTransitionSpec(away) + NavDisplay.predictivePopTransitionSpec { away() }
}
