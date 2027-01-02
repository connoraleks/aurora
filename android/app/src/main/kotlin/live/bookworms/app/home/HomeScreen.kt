package live.bookworms.app.home

import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDateTime
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import live.bookworms.app.clubs.ClubPanel
import live.bookworms.app.clubs.ClubsHere
import live.bookworms.app.clubs.ClubsNow
import live.bookworms.app.clubs.now
import live.bookworms.app.clubs.smallestYouRun
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.Me
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Beside
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.CoverShape
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.NO_SHARING
import live.bookworms.app.design.Overline
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Problem
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Wordmark
import live.bookworms.app.design.shareWords
import live.bookworms.app.friends.HomeNews
import live.bookworms.app.friends.Shown
import live.bookworms.app.friends.invitation
import live.bookworms.app.friends.isStill
import live.bookworms.app.friends.moment
import live.bookworms.app.goals.Goals
import live.bookworms.app.goals.YearGoalSheet
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.BooksPage
import live.bookworms.app.library.CoverButton
import live.bookworms.app.library.Held
import live.bookworms.app.library.MoreButton
import live.bookworms.app.library.NoBooks
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.ShelfState
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.library.named
import live.bookworms.app.library.reading
import live.bookworms.app.library.upNext
import live.bookworms.app.log.LogSheet
import live.bookworms.app.notifications.HeadButtons
import live.bookworms.app.notifications.NewForYouCard
import live.bookworms.app.notifications.NewsHere
import live.bookworms.app.push.PushAskCard
import live.bookworms.app.push.rememberAsking
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.stats.RingsToday
import live.bookworms.rules.Estimates
import live.bookworms.rules.GoalYear
import live.bookworms.rules.Greeting
import live.bookworms.rules.HomeCard
import live.bookworms.rules.HomeOrder
import live.bookworms.rules.Notification
import live.bookworms.rules.Percent
import live.bookworms.rules.PushAsk
import live.bookworms.rules.Trophy
import live.bookworms.rules.Words
import live.bookworms.rules.YearGoals

/**
 * Home (HomeView on the iPhone): the book you're in, your week, what else you're reading and what's
 * next. A tap on a book [open]s its page and one on the week your [stats] or your [goals]. [find] leads to Search and [import] to bringing your library. With
 * nothing on the go [next] offers some to read. A [notice] stands over the rest. Its cards stand in the order your [home] has. [toTop] goes up with each tap on the open tab, which
 * brings the page back to its top. [friends] who read now and who cheered you on stand around the book, and your [clubs] have a card too. The [race] is the one in the book you're in. A tap on what you're [almost] there on leads to that [trophy].
 */
@Composable
fun HomeScreen(
    shelf: ShelfModel, me: Me?, home: HomeCards, actions: BookActions, chapters: suspend (bookId: String) -> ChapterLists, start: GettingStarted, goal: Goals, find: () -> Unit, import: () -> Unit, stats: () -> Unit, goals: () -> Unit, friends: HomeFriends, clubs: ClubsHere, race: CardClubs, almost: AlmostThere, trophy: (key: String) -> Unit,
    toTop: Int = 0, now: () -> LocalDateTime = LocalDateTime::now, notice: (@Composable (Modifier) -> Unit)? = null, next: @Composable (Modifier) -> Unit, whatsNew: NewsHere? = null, open: (bookId: String) -> Unit,
) {
    var logging by rememberSaveable { mutableStateOf<String?>(null) }
    val books by shelf.books.collectAsStateWithLifecycle()
    val numbers by shelf.stats.collectAsStateWithLifecycle()
    val lost by shelf.statsLost.collectAsStateWithLifecycle()
    val order by home.order.collectAsStateWithLifecycle()
    val known by home.known.collectAsStateWithLifecycle()
    val near by almost.now.collectAsStateWithLifecycle()
    var arranging by rememberSaveable { mutableStateOf(false) }
    val scroll = rememberScrollState()
    val seen = remember { toTop }
    LaunchedEffect(toTop) { if (toTop != seen) scroll.animateScrollTo(0) }

    Shown { friends.activity.loadHome() }
    Shown(start::load)
    Shown { clubs.store.load() }
    val news by friends.activity.home.collectAsStateWithLifecycle()
    val at = moment(friends.now)
    val today = remember(at) { now().toLocalDate() }
    val ended = if (HomeCard.League in order.hidden) null else endedLeague(friends.league, today)
    val others = remember(news, at) { news.copy(reading = news.reading.filter { it.isStill(at) }) }

    // The cheers are off the page while they're cleared, so it's asked from here.
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val invite: () -> Unit = { me?.username?.let { if (!context.shareWords(invitation(it))) problem = NO_SHARING } }
    val closeInvitation: () -> Unit = { scope.launch { (start.close() as? Outcome.Failed)?.let { problem = it.words } } }
    /** The year Home asks for a goal for. Its sheet stays while the card goes. */
    val goalless = YearGoals.asks(numbers?.goalPrompt, today)
    var settingGoal by rememberSaveable { mutableStateOf<Int?>(null) }
    val clear: () -> Unit = { scope.launch { (friends.activity.clearCheers() as? Outcome.Failed)?.let { problem = it.words } } }

    /** New for you, without the cheers that stand over it. */
    val fresh = whatsNew?.store?.now?.collectAsStateWithLifecycle()?.value?.rows.orEmpty().let { rows -> remember(rows, news.cheers.isEmpty()) { Notification.forYou(rows, skipCheers = news.cheers.isNotEmpty()) } }

    val yours = clubs.now(at)
    val clubless = yours.lists?.clubs?.isEmpty() == true
    // Not on a first day with nobody to hear from yet.
    val alerting = rememberAsking(PushAsk.Place.Home).takeIf { yours.lists != null && (!clubless || news.friends.isNotEmpty()) }
    val first = remember(books) { books?.reading()?.firstOrNull() }
    val on = remember(first?.bookId, yours.lists) { first?.let { yours.lists?.on(it.bookId) } }
    val racing by race.now.collectAsStateWithLifecycle()
    key(on) { Shown { on?.let { race.load(it) } } }
    val besides: suspend () -> Unit = {
        coroutineScope {
            launch { clubs.store.load(force = true) }
            launch { whatsNew?.store?.load(force = true) }
            launch { on?.let { race.load(it) } }
            launch { if (today.dayOfWeek == DayOfWeek.MONDAY) friends.league.loadLast(force = true) }
            friends.activity.loadHome()
        }
    }
    BooksPage(shelf, besides) { state, trying, again ->
        BoxWithConstraints {
            val room = LocalPageRoom.current
            val direction = LocalLayoutDirection.current
            val sides = PaddingValues(start = room.calculateStartPadding(direction), end = room.calculateEndPadding(direction))
            // The page's width with its margins, as the iPhone measures it.
            val width = maxWidth - sides.calculateStartPadding(direction) - sides.calculateEndPadding(direction) + 40.dp
            Column(
                Modifier.fillMaxSize().verticalScroll(scroll).padding(top = room.calculateTopPadding() + 16.dp, bottom = room.calculateBottomPadding() + 24.dp),
                verticalArrangement = Arrangement.spacedBy(28.dp),
            ) {
                Column(Modifier.padding(sides), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                        Wordmark(mark = 18.dp, size = 20, modifier = Modifier.weight(1f))
                        HeadButtons()
                    }
                    Hello(me, now)
                    numbers?.let { Today(it, now) }
                    val old = (state as? ShelfState.Books)?.old
                    if (old != null) OutOfDate(old) else lost?.takeIf { numbers?.known == true }?.let { OutOfDate(it, what = "stats") }
                }
                notice?.invoke(Modifier.padding(sides).widthIn(max = 640.dp))
                when (state) {
                    ShelfState.Loading -> WhenSlow { Waiting(Modifier.padding(sides)) }
                    is ShelfState.Failed -> NoBooks(state.offline, trying, Modifier.padding(sides), again)
                    is ShelfState.Books, ShelfState.Empty -> {
                        val empty = state == ShelfState.Empty
                        // One card that asks something at a time, and the new year's goal comes first.
                        val day = when {
                            goalless != null -> FirstDay.Goal(goalless, later = goalless > today.year)
                            numbers == null && lost == null && YearGoals.askable(today) != null -> FirstDay.Wait
                            else -> start.today(hasBook = !empty, me)
                        }
                        Books(
                            books.orEmpty(), numbers, near, others, at, friends, clear, ended?.let { { modifier -> LastWeekCard(it, friends.activity.userId, friends.board, modifier) } }, yours.takeIf { !it.lists?.clubs.isNullOrEmpty() }?.let { { modifier -> YourClubs(it, alone = (state as? ShelfState.Books)?.old == null, modifier) } }, order, twoColumns(width, Theme.largeText), width >= STACKED, sides, { logging = it.id }, stats, goals, trophy, asksForGoal = goalless != null,
                            first = when (day) {
                                is FirstDay.Goal -> ({ GoalPrompt(day.year, day.later, { settingGoal = day.year }, { scope.launch { (goal.closePrompt(day.year) as? Outcome.Failed)?.let { problem = it.words } } }, it) })
                                is FirstDay.Invite -> ({ BringSomebody(invite, clubs.doors.start.takeIf { day.start }, yours.lists?.clubs?.let(::smallestYouRun)?.let { club -> { clubs.doors.invite(club.id) } }, closeInvitation, it) })
                                is FirstDay.Steps -> ({ GettingStartedCard(day, find, import, clubs.doors.all, { friends.doors.people(true) }, start::hide, it) })
                                // It says nothing of "Nothing on the go" until it's known which of the two it is.
                                FirstDay.Wait -> if (empty) ({}) else null
                                FirstDay.Nothing -> null
                            },
                            asks = empty && (day is FirstDay.Steps || day == FirstDay.Wait),
                            between = { NothingOnTheGo(find, it) },
                            club = racing?.takeIf { on != null && it.clubBookId == on.clubBookId }?.let { known ->
                                { CardClub(on!!, yours.lists!!.clubs.first { it.id == on.clubId }.name, known, first!!, race.userId, me, now().toLocalDate().toString()) { clubs.doors.club(on.clubId) } }
                            },
                            suggested = next, forYou = whatsNew.takeIf { fresh.isNotEmpty() || alerting != null }?.let { its -> { modifier ->
                                alerting?.let { PushAskCard(it, modifier, friendsOnly = clubless) }
                                if (fresh.isNotEmpty()) NewForYouCard(fresh, at, its, modifier)
                            } },
                        ) { open(it.bookId) }
                        // Not before it's known how you have it, or saving could undo that.
                        if (known) TextButton("Arrange Home", { arranging = true }, Modifier.padding(sides).align(Alignment.CenterHorizontally), style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
                    }
                }
            }
        }
    }
    problem?.let { Problem(it) { problem = null } }
    if (arranging) ArrangeHome(home) { arranging = false }
    settingGoal?.let { YearGoalSheet(listOf(GoalYear(it, goal = null, later = it > today.year)), goal) { settingGoal = null } }
    logging?.let { id ->
        // It may have left the library since, on another phone.
        val row = books?.find { it.id == id }
        if (row != null) LogSheet(row, { chapters(row.bookId) }, actions, { logging = null })
    }
}

/** At large text a column would hold a word or two a line. */
internal fun twoColumns(width: Dp, largeText: Boolean): Boolean = width >= if (largeText) 1150.dp else 600.dp

/** From here two columns each stand by themselves under the book and your week. */
private val STACKED = 800.dp

/** "Good morning, Ana.", or without a name until that's known. */
@Composable
private fun Hello(me: Me?, now: () -> LocalDateTime) {
    var words by remember { mutableStateOf(Greeting.at(now())) }
    LifecycleResumeEffect(Unit) {
        words = Greeting.at(now())
        onPauseOrDispose {}
    }
    Overline(words.overline)
    val name = me?.displayName?.takeIf { it.isNotBlank() }?.let(Words::firstName)
    Text(
        buildAnnotatedString {
            append(words.greeting)
            if (name == null) return@buildAnnotatedString append(".")
            append(", ")
            withStyle(SpanStyle(fontStyle = FontStyle.Italic, fontWeight = FontWeight.Normal)) { append("$name.") }
        },
        Modifier.semantics { heading() }, style = Theme.display(36, most = 1.35f),
    )
}

/** Today's goal. What was kept from another day says nothing of today. */
@Composable
private fun Today(stats: ReadingStats, now: () -> LocalDateTime) {
    var day by remember { mutableStateOf(now().toLocalDate()) }
    LifecycleResumeEffect(Unit) {
        day = now().toLocalDate()
        onPauseOrDispose {}
    }
    if (stats.today == "$day") RingsToday(stats.rings)
}

/**
 * What's on Home of your [books] and of the [news] of others, in your [order]. What a new reader
 * is told [first] stands under the book you're in, or over everything without one. With none on the
 * go the book's place has what's said [between] books, unless that [asks] for a book already, and some that
 * are [suggested]. On a Monday how the [league] ended goes with who reads now. With [twoColumns] the usual Home has your week beside the book you're in, or the
 * first list while there's none to show, your [clubs] beside what else you're reading, or on a [wide] page under your week, and what's next runs the width of the page. Any other order
 * stands two to a row. The cheers you got, what else is new [for you][forYou] and who reads now go under the book while it's first. Else
 * what's new goes on top.
 */
@Composable
private fun Books(
    books: List<ShelfRow>, stats: ReadingStats?, almost: Trophy?, news: HomeNews, now: Instant, friends: HomeFriends, clear: () -> Unit, league: (@Composable (Modifier) -> Unit)?, clubs: (@Composable (Modifier) -> Unit)?, order: HomeOrder, twoColumns: Boolean, wide: Boolean, sides: PaddingValues, log: (ShelfRow) -> Unit, openStats: () -> Unit, openGoals: () -> Unit, openTrophy: (key: String) -> Unit, asksForGoal: Boolean,
    first: (@Composable (Modifier) -> Unit)?, asks: Boolean, between: @Composable (Modifier) -> Unit, club: (@Composable () -> Unit)?, suggested: @Composable (Modifier) -> Unit, forYou: (@Composable (Modifier) -> Unit)?, open: (ShelfRow) -> Unit,
) {
    val reading = remember(books) { books.reading() }
    val next = remember(books) { books.upNext().take(NEXT) }
    val alone = HomeCard.Current in order.hidden
    val also = if (alone) reading else reading.drop(1)
    val numbers = stats?.takeIf { it.known }
    val book = reading.firstOrNull()
    val lead = @Composable { modifier: Modifier -> if (book != null) Current(book, stats, club, { log(book) }, { open(book) }, modifier) else if (asks) first?.invoke(modifier) else between(modifier) }
    val others = @Composable { modifier: Modifier -> AlsoReading(if (alone) "Reading" else "Also reading", also, stats, open, modifier) }
    val inner = Modifier.padding(sides)
    val narrow = inner.widthIn(max = 640.dp)

    val cheered = news.cheers.isNotEmpty()
    val told: (@Composable (Modifier) -> Unit)? = if (!cheered && forYou == null) null else ({
        if (cheered) CheersForYou(news.cheers, friends.cheers, clear, it)
        forYou?.invoke(it)
    })
    // Without your week the one you're closest to stands on a card of its own.
    val week = @Composable { compact: Boolean, modifier: Modifier ->
        if (numbers != null) WeekCard(numbers, compact, almost, openStats, openGoals, openTrophy, modifier, asked = asksForGoal) else if (almost != null) AlmostThereCard(almost, openTrophy, modifier)
    }
    val readers = @Composable { room: PaddingValues -> ReadingNowRow(news.reading, news.friends, now, friends.doors, room) }

    if (!twoColumns || !order.usual || order.hidden.any { it !in HomeOrder.STRIPS }) {
        val cards = order.order.filter {
            it !in order.hidden && when (it) {
                HomeCard.League -> league != null
                HomeCard.Friends -> news.reading.isNotEmpty()
                HomeCard.Week -> numbers != null || almost != null
                HomeCard.Also -> also.isNotEmpty()
                HomeCard.Clubs -> clubs != null
                HomeCard.Next -> next.isNotEmpty()
                else -> true
            }
        }
        val card: @Composable (HomeCard, Modifier) -> Unit = { it, modifier ->
            when (it) {
                HomeCard.Week -> week(false, modifier)
                HomeCard.Also -> others(modifier)
                HomeCard.Clubs -> clubs?.invoke(modifier)
                HomeCard.Next -> UpNext(next, sides, open)
                HomeCard.League -> league?.invoke(modifier)
                HomeCard.Friends -> readers(sides)
                else -> if (book != null) lead(modifier) else {
                    if (!asks) between(modifier)
                    suggested(modifier)
                }
            }
        }
        val led = HomeOrder.lead(cards)
        if (led == null) {
            told?.invoke(narrow)
            repeat(HomeOrder.strips(cards)) { card(cards[it], inner) }
        }
        if (book == null || led == null) first?.invoke(narrow)
        val follows = first?.takeIf { book != null && led != null }
        if (!twoColumns) {
            if (led == null) for (it in cards.drop(HomeOrder.strips(cards))) card(it, inner) else {
                card(HomeCard.Current, inner)
                told?.invoke(narrow)
                for (it in led.strips) card(it, inner)
                follows?.invoke(narrow)
                for (it in listOfNotNull(led.side) + led.rest) card(it, inner)
            }
            return
        }
        val under = led != null && (told != null || follows != null || led.strips.isNotEmpty())
        if (led != null && under) {
            val lot = @Composable { modifier: Modifier, room: PaddingValues ->
                card(HomeCard.Current, modifier)
                told?.invoke(modifier)
                for (it in led.strips) if (it == HomeCard.Friends) readers(room) else card(it, modifier)
                follows?.invoke(modifier)
            }
            // An empty library may have nothing to suggest, which would leave half a row empty.
            val side = led.side.takeIf { !asks }
            if (side == null) lot(inner, sides) else Row(inner, horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(28.dp)) { lot(Modifier, PaddingValues()) }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(28.dp)) { card(side, Modifier) }
            }
        }
        val left = when {
            led == null -> cards.drop(HomeOrder.strips(cards))
            !under -> cards
            !asks -> led.rest
            else -> listOfNotNull(led.side) + led.rest
        }
        for (row in if (!asks) HomeOrder.rows(left) else left.map(::listOf)) {
            when {
                row.size == 1 -> card(row[0], if (row[0] == HomeCard.Current) narrow else inner)
                book != null && numbers != null && row.toSet() == setOf(HomeCard.Current, HomeCard.Week) -> Row(inner.height(IntrinsicSize.Max), horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                    for (it in row) {
                        val half = Modifier.weight(1f).fillMaxHeight()
                        if (it == HomeCard.Week) week(true, half) else lead(half)
                    }
                }
                else -> Row(inner, horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                    for (it in row) Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(28.dp)) { card(it, Modifier) }
                }
            }
        }
        return
    }
    val anyoneReads = news.reading.isNotEmpty() && HomeCard.Friends !in order.hidden
    val under = @Composable {
        told?.invoke(narrow)
        league?.invoke(inner)
        if (anyoneReads) readers(sides)
        if (book != null) first?.invoke(narrow)
    }
    if (book == null && !asks) first?.invoke(narrow)
    if (numbers != null) {
        Row(inner.height(IntrinsicSize.Max), horizontalArrangement = Arrangement.spacedBy(20.dp)) {
            lead(Modifier.weight(1f).fillMaxHeight())
            week(true, Modifier.weight(1f).fillMaxHeight())
        }
        // With nothing for the column under the book the clubs would stand beside a hole.
        val columns = wide && clubs != null && (told != null || league != null || anyoneReads || book == null || first != null || also.isNotEmpty())
        if (columns) {
            Columns(inner, {
                told?.invoke(Modifier)
                league?.invoke(Modifier)
                if (anyoneReads) readers(PaddingValues())
                if (book != null) first?.invoke(Modifier)
                if (reading.isEmpty()) suggested(Modifier)
                if (also.isNotEmpty()) others(Modifier)
            }) { clubs(Modifier) }
            if (next.isNotEmpty()) UpNext(next, sides, open)
            return
        }
        under()
        if (reading.isEmpty()) suggested(narrow)
        val beside = clubs != null && (also.isNotEmpty() || next.isNotEmpty())
        if (beside) Columns(inner, { if (also.isNotEmpty()) others(Modifier) else UpNext(next, PaddingValues(), open) }) { clubs?.invoke(Modifier) } else {
            if (also.isNotEmpty()) others(inner)
            clubs?.invoke(narrow)
        }
        if (next.isNotEmpty() && (!beside || also.isNotEmpty())) UpNext(next, sides, open)
        return
    }
    if (clubs != null) {
        Columns(inner, { lead(Modifier) }) {
            week(false, Modifier)
            clubs(Modifier)
        }
        under()
        if (reading.isEmpty()) suggested(narrow)
        if (also.isNotEmpty()) others(inner)
        if (next.isNotEmpty()) UpNext(next, sides, open)
        return
    }
    if (also.isEmpty() && next.isEmpty()) {
        lead(narrow)
        under()
        week(false, narrow)
        if (reading.isEmpty()) suggested(narrow)
        return
    }
    Row(inner, horizontalArrangement = Arrangement.spacedBy(20.dp)) {
        lead(Modifier.weight(1f))
        Box(Modifier.weight(1f)) { if (also.isNotEmpty()) others(Modifier) else UpNext(next, PaddingValues(), open) }
    }
    under()
    week(false, narrow)
    if (also.isNotEmpty() && next.isNotEmpty()) UpNext(next, sides, open)
    if (reading.isEmpty()) suggested(narrow)
}

/** Two columns, each with what it has under each other. */
@Composable
private fun Columns(modifier: Modifier, left: @Composable () -> Unit, right: @Composable () -> Unit) = Row(modifier, horizontalArrangement = Arrangement.spacedBy(20.dp)) {
    for (column in listOf(left, right)) Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(28.dp)) { column() }
}

/** How many of what's next stand on Home. The Library has them all. */
private const val NEXT = 10

/** The book you're in with the [club] that reads it too, how far you are, and a button to log more. A tap anywhere else opens its page. */
@Composable
private fun Current(row: ShelfRow, stats: ReadingStats?, club: (@Composable () -> Unit)?, log: () -> Unit, open: () -> Unit, modifier: Modifier = Modifier) = Held(row, modifier) { hold ->
    val large = Theme.largeText
    val cover = @Composable { Cover(row, 96.dp) }
    val words = @Composable { room: Modifier ->
        Column(room, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Overline("Continue reading", Theme.colors.accent)
            Text(row.book.title, maxLines = if (large) 6 else 3, overflow = TextOverflow.Ellipsis, style = Theme.display(24))
            Authors(row, Theme.callout)
            club?.invoke()
        }
    }
    GlassPanel(Modifier.fillMaxSize().clip(PanelShape).combinedClickable(onClickLabel = "Open book page", onLongClickLabel = hold?.says, onLongClick = hold?.act, onClick = open)) {
        Column(verticalArrangement = Arrangement.spacedBy(18.dp)) {
            if (large) {
                Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    cover()
                    words(Modifier)
                }
            } else {
                Row(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                    cover()
                    words(Modifier.weight(1f))
                }
            }
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Beside(Modifier.fillMaxWidth(), under = 4.dp) {
                    Text(Percent.text(row.percent), color = Theme.colors.inkMuted, style = Theme.body)
                    stats?.estimates?.get(row.id)?.let {
                        Text(listOfNotNull(it.remaining, Estimates.finishText(it, stats.today)).joinToString(" · "), color = Theme.colors.inkMuted, style = Theme.footnote)
                    }
                }
                ProgressLine(row.percent)
            }
            if (large) {
                PillButton("Log progress", log, Modifier.fillMaxWidth())
            } else {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                    PillButton("Log progress", log)
                    Chevron()
                }
            }
        }
    }
}

internal val PanelShape = RoundedCornerShape(24.dp)

/** What's said beside a cover says its title and author, so TalkBack needn't hear them twice. */
@Composable
private fun Cover(row: ShelfRow, width: Dp, small: Boolean = false) =
    Box(Modifier.clearAndSetSemantics {}) { BookCover(row.book.title, row.book.authors.firstOrNull(), row.coverUrl, Modifier.width(width), small) }

@Composable
private fun Authors(row: ShelfRow, style: TextStyle) {
    if (row.book.authors.isNotEmpty()) Text(row.book.authors.joinToString(), color = Theme.colors.inkMuted, maxLines = if (Theme.largeText) 3 else 1, overflow = TextOverflow.Ellipsis, style = style)
}

@Composable
private fun NothingOnTheGo(find: () -> Unit, modifier: Modifier) = GlassPanel(modifier.fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Overline("Nothing on the go")
        Text("Add what you're reading now. Paper, Kindle and audiobooks all count; you log progress as you go.", color = Theme.colors.inkMuted)
        PillButton("Add a book", find)
    }
}

@Composable
private fun Named(name: String, modifier: Modifier = Modifier) = Text(name, modifier.semantics { heading() }, style = Theme.display(22))

/** How many of your clubs have a card on Home. Social has them all. */
private const val CLUBS = 3

/** The first of your clubs, as Social shows them. [alone]: when they may be old, nothing else on the page has said so. */
@Composable
private fun YourClubs(now: ClubsNow, alone: Boolean, modifier: Modifier) = Column(modifier, verticalArrangement = Arrangement.spacedBy(12.dp)) {
    val lists = now.lists ?: return@Column
    if (lists.clubs.size > CLUBS) Beside(Modifier.fillMaxWidth()) {
        Named("Your clubs")
        CardAction("See all ${Words.formatCount(lists.clubs.size)}", onClick = now.doors.all)
    } else Named("Your clubs")
    if (alone) now.trouble?.let { OutOfDate(it, what = "clubs") }
    for (club in lists.clubs.take(CLUBS)) key(club.id) { ClubPanel(club, lists.cards[club.id], now.books, now.doors) }
}

@Composable
private fun AlsoReading(name: String, rows: List<ShelfRow>, stats: ReadingStats?, open: (ShelfRow) -> Unit, modifier: Modifier = Modifier) = Column(modifier, verticalArrangement = Arrangement.spacedBy(12.dp)) {
    Named(name)
    GlassPanel(Modifier.fillMaxWidth(), padding = 0.dp) {
        Column(Modifier.padding(vertical = 10.dp)) {
            rows.forEachIndexed { i, row ->
                if (i > 0) RowDivider(Modifier.padding(horizontal = 20.dp))
                Line(row, stats) { open(row) }
            }
        }
    }
}

/** A book on a line of its own. */
@Composable
private fun Line(row: ShelfRow, stats: ReadingStats?, open: () -> Unit) = Held(row) { hold ->
    Row(
        Modifier.fillMaxWidth().combinedClickable(onClickLabel = "Open book page", onLongClickLabel = hold?.says, onLongClick = hold?.act, onClick = open)
            .padding(start = 20.dp, end = if (hold == null) 20.dp else 8.dp, top = 10.dp, bottom = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Cover(row, 44.dp, small = true)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Text(row.book.title, maxLines = if (Theme.largeText) 4 else 2, overflow = TextOverflow.Ellipsis, style = Theme.display(17))
            Authors(row, Theme.footnote)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                ProgressLine(row.percent, Modifier.weight(1f))
                Text(Percent.text(row.percent), color = Theme.colors.inkMuted, style = Theme.footnote)
            }
            stats?.estimates?.get(row.id)?.let { Text(Estimates.finishText(it, stats.today) ?: it.remaining, color = Theme.colors.inkMuted, style = Theme.footnote) }
        }
        if (hold == null) Chevron() else MoreButton(row)
    }
}

/** What you want to read, in a row that runs off the page's [sides]. */
@Composable
private fun UpNext(rows: List<ShelfRow>, sides: PaddingValues, open: (ShelfRow) -> Unit) = Column {
    Named("Up next", Modifier.padding(sides))
    val width = if (Theme.largeText) 150.dp else 110.dp
    Row(Modifier.horizontalScroll(rememberScrollState()).padding(sides).padding(top = 14.dp, bottom = 26.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        for (row in rows) {
            CoverButton(row, row.named, { open(row) }, Modifier.width(width)) {
                // Without art the cover itself says the title.
                if (row.coverUrl != null) Text(row.book.title, Modifier.padding(top = 8.dp), color = Theme.colors.inkMuted, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
            }
        }
    }
}

/** Where the book you're in will be. */
@Composable
private fun Waiting(modifier: Modifier) = GlassPanel(modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "Loading your books" }) {
    val bar = @Composable { room: Modifier -> Box(room.background(Theme.card.surface, RoundedCornerShape(6.dp))) }
    Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        Box(Modifier.size(88.dp, 132.dp).background(Theme.card.surface, CoverShape))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            bar(Modifier.size(130.dp, 12.dp))
            bar(Modifier.fillMaxWidth().height(24.dp))
            bar(Modifier.size(100.dp, 14.dp))
        }
    }
}
