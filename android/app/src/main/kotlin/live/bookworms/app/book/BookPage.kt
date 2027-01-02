package live.bookworms.app.book

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.PullToRefreshDefaults
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlin.math.roundToInt
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.BookDetails
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.MoreLike
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.NO_SHARING
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.RoundButton
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.page
import live.bookworms.app.design.rememberGlow
import live.bookworms.app.design.shareWords
import live.bookworms.app.friends.KnownBookNotes
import live.bookworms.app.friends.LendRow
import live.bookworms.app.friends.LoanMoves
import live.bookworms.app.friends.Offers
import live.bookworms.app.friends.ReviewMoves
import live.bookworms.app.friends.SharedBook
import live.bookworms.app.friends.rememberBuddyMoves
import live.bookworms.app.friends.rememberLoanMoves
import live.bookworms.app.friends.rememberNoteMoves
import live.bookworms.app.friends.shared
import live.bookworms.app.goals.FinishBySheet
import live.bookworms.app.goals.Goals
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.LocalBookMenu
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.TagStore
import live.bookworms.app.library.key
import live.bookworms.app.log.LogSheet
import live.bookworms.app.log.Timed
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.share.SharePictureSheet
import live.bookworms.app.shell.AuthorKey
import live.bookworms.app.shell.AwardKey
import live.bookworms.app.shell.ChaptersKey
import live.bookworms.app.shell.DiscoverKey
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.OpenedPage
import live.bookworms.app.timer.TimerModel
import live.bookworms.rules.Borrowing
import live.bookworms.rules.FinishTimes
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Lending
import live.bookworms.rules.Moment
import live.bookworms.rules.Person
import live.bookworms.rules.WebLinks

/** What lies over a book's page. */
private enum class Over { Log, FinishDate, FinishBy, Review, Details, Cover, Picture, Remove }

/** Runs a change, and says when it didn't happen. */
private class Doing(private val scope: CoroutineScope, val say: (String) -> Unit) {
    var finishing by mutableStateOf(false)
        private set

    fun run(change: suspend () -> Outcome) {
        scope.launch { (change() as? Outcome.Failed)?.let { say(it.words) } }
    }

    fun finish(change: suspend () -> Outcome) = run {
        finishing = true
        try {
            change()
        } finally {
            finishing = false
        }
    }
}

/**
 * A book: what it is, where you are with it, what it's about, and your copy's switches. [leave]
 * closes the page because the book left your library, and [back] because you want to. [openTag] leads
 * to all your books with a tag. [crowd] is the others. Books [alike] stand at its foot.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BookPage(model: BookModel, actions: BookActions, adding: Adding, timer: TimerModel, tags: TagStore, goals: Goals, studio: PictureStudio, crowd: BookCrowd, open: (OpenedPage) -> Unit, openTag: (tag: String) -> Unit, back: () -> Unit, leave: () -> Unit, alike: @Composable (MoreLike) -> Unit = {}) {
    val now by model.state.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.shown() } }
    // While the page goes, it still shows the book that went.
    val last = remember { arrayOf(now) }
    val state = if (now.gone) last[0] else now.also { last[0] = it }
    LaunchedEffect(now.gone) {
        if (now.gone) {
            last[0].copy?.let { actions.tellGone(it.id) }
            leave()
        }
    }

    var over by rememberSaveable { mutableStateOf<Over?>(null) }
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    /** A sheet of its own: your copy comes while it's still open. */
    var alreadyRead by rememberSaveable { mutableStateOf(false) }
    /** Whose review you're reporting. */
    var reporting by rememberSaveable { mutableStateOf<String?>(null) }
    /** What its quotes opened. */
    var quoting by rememberSaveable(stateSaver = keptAsText<Quoting?>()) { mutableStateOf(null) }
    val scope = rememberCoroutineScope()
    val doing = remember { Doing(scope) { problem = it } }
    val saved by model.quotes.state.collectAsStateWithLifecycle()
    val lists by crowd.friends.lists.collectAsStateWithLifecycle()
    /** Nothing of theirs is on the page. */
    val blocked = remember(lists) { lists?.blocked.orEmpty().mapTo(HashSet()) { it.id } }
    val sent by crowd.notes.books.collectAsStateWithLifecycle()
    LaunchedEffect(crowd.notes, model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { crowd.notes.loadBook(model.bookId) } }
    val reads by crowd.buddies.mine.collectAsStateWithLifecycle()
    LaunchedEffect(crowd.buddies, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { crowd.buddies.load() } }
    val yours by crowd.lending.store.mine.collectAsStateWithLifecycle()
    LaunchedEffect(crowd.lending.store, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { crowd.lending.store.load() } }
    val theirs by crowd.lending.store.offers.collectAsStateWithLifecycle()
    LaunchedEffect(crowd.lending.store, model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { crowd.lending.store.loadOffers(model.bookId) } }
    val loans = Loans(
        yours.borrowing?.let { Lending.onPage(model.bookId, it) },
        // With one of them here, the others aren't offered.
        theirs[model.bookId]?.copies?.takeIf { all -> all.isNotEmpty() && all.none { it.withMe } }?.let { Offers(it, crowd.lending.today(), crowd.doors.lending.copy) },
        unheard = yours.borrowing == null && yours.old != null, rememberLoanMoves(crowd.lending.store, crowd.lending.today()), crowd.doors.messages.write,
    )
    val noteMoves = rememberNoteMoves(crowd.notes, crowd.activity.userId, crowd.doors.person)
    val buddyMoves = rememberBuddyMoves(crowd.buddies, crowd.activity.userId, crowd.now(), crowd.doors.buddyRead)
    val shareIt = { crowd.share(state.copy?.shared() ?: SharedBook(model.bookId, state.title)) }
    val said = @Composable {
        QuotesRow(state, model.bookId, saved.copy(others = saved.others.filter { it.userId !in blocked }), QuoteMoves({ scope.launch { model.quotes.load() } }, { quote -> doing.run { model.quotes.pin(quote.id, !quote.pinned) } }, doing.say) { quoting = it })
        RowDivider()
        FriendsRow(
            sent[model.bookId] ?: KnownBookNotes(), reads.copy(reads = reads.reads?.filter { it.book.id == model.bookId }), crowd.activity.userId, crowd.covers, crowd.now(), noteMoves, buddyMoves,
            {
                scope.launch { crowd.notes.loadBook(model.bookId) }
                scope.launch { crowd.buddies.load(force = true) }
            },
            shareIt,
        )
    }

    val yourTags by tags.index.collectAsStateWithLifecycle()
    val tagged = state.copy?.let { copy ->
        yourTags?.let { all -> TagMoves(all.on(copy.id), all.all, { tag -> doing.run { tags.add(copy.id, tag) } }, { tag -> doing.run { tags.remove(copy.id, tag) } }, openTag) }
    }

    val cheering by crowd.activity.cheering.collectAsStateWithLifecycle()
    val clubs by crowd.clubs.lists.collectAsStateWithLifecycle()
    val cards = clubs?.cards.orEmpty()
    val people = state.readers?.let { readers -> remember(readers, cheering, blocked, state.copy, clubs, state.estimate, state.today) { PeopleRows.of(readers, crowd.activity.userId, blocked, cheering, state.copy, cards, clubs?.clubs?.mapTo(HashSet()) { it.id }, state.estimate, state.today) } }
    // How much is new in their discussions comes with your clubs.
    LaunchedEffect(crowd.clubs, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { crowd.clubs.load() } }
    val you by crowd.you.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val yourPeople = YourPeople(
        people, ReviewMoves(crowd.activity.userId, crowd.covers, crowd.doors, crowd.activity::cheer), { reporting = it },
        { if (!context.shareWords(WebLinks.book(model.bookId))) problem = NO_SHARING }, shareIt, ClubWays(crowd.clubDoors, you),
    ).takeIf { people != null || !state.readersFailed }

    val found = FoundBook(state.title, authors = state.authors, bookId = model.bookId)
    val busy by adding.busy.collectAsStateWithLifecycle()
    val add = @Composable { AddCard(found.key in busy, { doing.run { adding.add(found, it) } }) { alreadyRead = true } }

    val room = LocalPageRoom.current
    val direction = LocalLayoutDirection.current
    val start = room.calculateStartPadding(direction)
    val end = room.calculateEndPadding(direction)
    val top = room.calculateTopPadding()
    val pull = rememberPullToRefreshState()
    var asked by remember { mutableStateOf(false) }
    val light = state.coverUrl?.let { rememberGlow(remember(it, state.title) { listOf(GlowBook(model.bookId, state.title, it)) }) }
    Box(Modifier.page(light)) {
        PullToRefreshBox(
            asked,
            {
                scope.launch {
                    asked = true
                    try {
                        crowd.clubs.load(force = true)
                        crowd.notes.loadBook(model.bookId)
                        crowd.buddies.load(force = true)
                        crowd.lending.store.load(force = true)
                        crowd.lending.store.loadOffers(model.bookId, force = true)
                        model.reload()
                    } finally {
                        asked = false
                    }
                }
            },
            Modifier.fillMaxSize(), pull,
            indicator = {
                PullToRefreshDefaults.Indicator(pull, asked, Modifier.align(Alignment.TopCenter).padding(top = top), containerColor = Theme.card.surfaceRaised, color = Theme.card.accent)
            },
        ) {
            BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
                // The page's width with its margins, as the iPhone measures it.
                val width = maxWidth - start - end + 40.dp
                val scroll = rememberScrollState()
                Box(Modifier.fillMaxSize().imePadding().verticalScroll(scroll), contentAlignment = Alignment.TopCenter) {
                    Box(
                        Modifier.padding(start = start, end = end, top = top + BAR + 8.dp, bottom = room.calculateBottomPadding() + 40.dp).widthIn(max = 1180.dp).fillMaxWidth(),
                        contentAlignment = Alignment.TopCenter,
                    ) {
                        when (state.page) {
                            BookState.Page.Loading -> CircularProgressIndicator(Modifier.padding(top = 60.dp).size(32.dp).semantics { contentDescription = "Looking for it in your library" }, color = Theme.colors.inkMuted)
                            BookState.Page.NotFound -> Text("Book not found", Modifier.padding(top = 60.dp), textAlign = TextAlign.Center, style = Theme.display(22))
                            BookState.Page.Failed -> Failed(Modifier.padding(top = 60.dp)) { scope.launch { model.reload() } }
                            BookState.Page.Shown -> Column(verticalArrangement = Arrangement.spacedBy(32.dp)) {
                                Cards(state, BookPageLayout.of(width, Theme.largeText), scroll::animateScrollTo, { scroll.value }, top + BAR, actions, adding, timer, doing, tagged, said, { LendRow(it, crowd.lending, state.private == true) }, loans, yourPeople, add, { over = it }, { open(ChaptersKey(model.bookId)) }, { open(AuthorKey(it)) }, { open(DiscoverKey(it)) }, { open(AwardKey(it)) }) {
                                    scope.launch { model.reload() }
                                    if (loans.unheard) scope.launch { crowd.lending.store.load(force = true) }
                                }
                                // Comics have their series.
                                if (state.title.isNotEmpty() && state.comicKind == null) alike(MoreLike(state.title, state.authors, model.bookId))
                            }
                        }
                    }
                }
            }
        }
        RoundButton(R.drawable.back, "Back", back, Modifier.align(Alignment.TopStart).padding(start = start, top = top + 4.dp))
        state.copy?.let { copy -> MoreMenu(copy, Modifier.align(Alignment.TopEnd).padding(end = end, top = top + 4.dp)) { over = it } }
    }

    state.copy?.let { copy ->
        when (over) {
            Over.Log -> {
                // As it was when the sheet opened.
                val timed by rememberSaveable { mutableStateOf(timer.now.value?.takeIf { it.shelfId == copy.id }?.let { Timed(timer.minutes(copy.id)) }) }
                LogSheet(copy, { model.chapters() }, actions, { over = null }, timed)
            }
            Over.FinishDate -> FinishDateSheet(copy, actions) { over = null }
            Over.FinishBy -> state.finish?.let { FinishBySheet(copy, it, goals) { over = null } }
            Over.Review -> ReviewSheet(copy, actions, { if (over == Over.Review) over = null }, removeBook = if (copy.status == "finished") ({ over = Over.Remove }) else null)
            Over.Details -> EditDetailsSheet(copy, remember { model.titleSeries(copy.id) }, state.canSetKind, actions) { over = null }
            Over.Cover -> CoverSheet(copy, actions, { doing.run { actions.chooseCover(copy, it) } }) { over = null }
            Over.Picture -> SharePictureSheet(Moment.Finished(model.bookId, state.title), studio) { over = null }
            Over.Remove -> Question(
                "Remove this book from your library?", "Remove", { doing.run { actions.remove(copy) } },
                message = "Its progress history, rating and review go too.",
            ) { over = null }
            null -> {}
        }
    }
    if (alreadyRead) AlreadyReadSheet(found, adding, actions.notes) { alreadyRead = false }
    reporting?.let { whose -> ReportSheet("Report review", { reason, details -> model.report(whose, reason, details) }) { reporting = null } }
    quoting?.let { QuotingSheet(it, state.asSpaceBook(model.bookId), { model.quotes }, model::chapters, studio, actions.notes, doing::run) { quoting = null } }
    problem?.let { Problem(it) { problem = null } }
}

/** How much of the top the round buttons take. */
private val BAR = 56.dp

/** Your people and the book, null until they're known, and what can be done with them. */
private class YourPeople(val rows: PeopleRows?, val moves: ReviewMoves, val report: (userId: String) -> Unit, val share: () -> Unit, val recommend: () -> Unit, val ways: ClubWays)

/** The friend's copy you have of the book, the ones you could ask for, whether that couldn't be asked, and what can be done. */
private class Loans(val here: Borrowing?, val offers: Offers?, val unheard: Boolean, val moves: LoanMoves, val write: (Person) -> Unit)

/** The cards, one under the other or beside each other. */
@Composable
private fun Cards(
    state: BookState, layout: BookPageLayout, scrollTo: suspend (Int) -> Unit, scrolled: () -> Int, bar: Dp,
    actions: BookActions, adding: Adding, timer: TimerModel, doing: Doing, tags: TagMoves?, said: @Composable () -> Unit, lend: @Composable (ShelfRow) -> Unit, loans: Loans, yours: YourPeople?, add: @Composable () -> Unit, open: (Over) -> Unit, chapters: () -> Unit, author: (name: String) -> Unit, genre: (slug: String) -> Unit, award: (BookDetails.Award) -> Unit, again: () -> Unit,
) {
    var summary by rememberSaveable { mutableStateOf(false) }
    var readers by rememberSaveable { mutableStateOf(false) }
    val folds = Folds(summary, readers, { summary = !summary }, { readers = !readers })

    val timed by timer.now.collectAsStateWithLifecycle()

    val scope = rememberCoroutineScope()
    val clear = with(LocalDensity.current) { bar.toPx() }
    fun goTo(where: () -> Float) = scope.launch {
        withFrameNanos {} // It opens first, so there is room to scroll.
        withFrameNanos {}
        scrollTo((scrolled() + where() - clear).roundToInt().coerceAtLeast(0))
    }

    // The rating beside the title leads to what readers say, further down.
    var readersAt by remember { mutableFloatStateOf(0f) }
    fun showReaders() {
        readers = true
        goTo { readersAt }
    }

    // And how quickly others got through it to everybody's days. Those are open once you have yours.
    var turned by rememberSaveable { mutableStateOf<Boolean?>(null) }
    val timesOpen = turned ?: (state.copy?.status == "finished")
    var timesAt by remember { mutableFloatStateOf(0f) }

    val hero = @Composable { BookHero(state, tags, wide = layout == BookPageLayout.TwoCards, onRating = ::showReaders, author, genre, onCover = if (state.copy == null) null else ({ open(Over.Cover) })) }
    val standing = @Composable {
        state.copy?.let { copy ->
            StateCard(
                state, copy,
                BookMoves(
                    setStatus = { doing.run { actions.setStatus(copy, it) } },
                    finishToday = { doing.finish { actions.finishToday(copy) } },
                    log = { open(Over.Log) },
                    finishEarlier = { open(Over.FinishDate) },
                    startTimer = if (timed?.shelfId == copy.id) null else ({ scope.launch { timer.start(copy) } }),
                    rate = { doing.run { actions.rate(copy, it) } },
                    review = { open(Over.Review) },
                    share = if (state.private == false) ({ open(Over.Picture) }) else null,
                    times = {
                        turned = true
                        goTo { timesAt }
                    },
                ),
                doing.finishing,
                pace = yours?.rows?.let { FinishTimes.pace(it.times, yours.moves.me) },
            )
        } ?: add()
        loans.here?.let { BorrowedCard(it, loans.moves, loans.write) }
        if (state.failed || loans.unheard) Unloaded(state.loading, again)
    }
    // Once you've begun it, that's a row of "More".
    val getting = (state.copies != null || loans.offers != null) && (state.copy == null || state.copy.status == "want_to_read")
    val about = @Composable { modifier: Modifier ->
        val it = @Composable { within: Modifier -> AboutBook(state, folds, award, within, Modifier.onGloballyPositioned { at -> readersAt = at.positionInRoot().y }) }
        if (!getting) it(modifier) else Column(modifier, verticalArrangement = Arrangement.spacedBy(16.dp)) {
            it(Modifier)
            GetACopyCard(state.copies, loans.offers, doing.say)
        }
    }
    val more = @Composable { modifier: Modifier ->
        state.copy?.let { copy -> MoreCard(state, copy, loans.offers, said, { on -> doing.run { actions.setPrivate(copy, on) } }, { on -> doing.run { actions.setSpoilerShield(copy, on) } }, { entry -> doing.run { actions.deleteLog(copy, entry.id) } }, chapters, { open(Over.FinishBy) }, tags, { lend(copy) }, doing.say, modifier) } ?: MoreCard(said, modifier)
    }
    val run = state.run
    // Your people, and an issue's series.
    val people: (@Composable () -> Unit)? = if (yours == null && run == null) null else ({
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            if (yours != null) PeopleCard(yours.rows, yours.moves, timesOpen, PeopleActs({ turned = !timesOpen }, yours.report, yours.share, yours.recommend), yours.ways, times = Modifier.onGloballyPositioned { timesAt = it.positionInRoot().y })
            if (run != null) ComicCard(run, state.book?.seriesPosition, adding)
        }
    })
    val gap = Arrangement.spacedBy(16.dp)
    when (layout) {
        BookPageLayout.Single -> Column(verticalArrangement = gap) {
            hero()
            standing()
            about(Modifier)
            people?.invoke()
            more(Modifier)
        }
        BookPageLayout.TwoCards -> Column(verticalArrangement = gap) {
            hero()
            standing()
            TwoCards(Modifier, about, people, more)
        }
        BookPageLayout.SideBySide -> Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) {
            Column(Modifier.width(LEADING), verticalArrangement = gap) {
                hero()
                standing()
                more(Modifier)
            }
            Column(Modifier.weight(1f), verticalArrangement = gap) {
                about(Modifier)
                people?.invoke()
            }
        }
        BookPageLayout.SideBySideTwoCards -> Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) {
            Column(Modifier.width(LEADING), verticalArrangement = gap) {
                hero()
                standing()
            }
            TwoCards(Modifier.weight(1f), about, people, more)
        }
    }
}

/** The cards in two columns. What others say stands beside what it's about, with yours under it. */
@Composable
private fun TwoCards(modifier: Modifier, about: @Composable (Modifier) -> Unit, people: (@Composable () -> Unit)?, more: @Composable (Modifier) -> Unit) =
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        if (people == null) {
            about(Modifier.weight(1f))
            more(Modifier.weight(1f))
        } else {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                about(Modifier)
                more(Modifier)
            }
            Column(Modifier.weight(1f)) { people() }
        }
    }

/** How wide the heading's column is, with the cards beside it (PageColumns on the iPhone). */
private val LEADING = 360.dp

/** Something didn't come. What the phone knows is still there. */
@Composable
private fun Unloaded(trying: Boolean, again: () -> Unit) = Beside(Modifier.fillMaxWidth()) {
    Text("Couldn't load the rest of this book.", Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted, style = Theme.callout)
    TextButton("Try again", again, enabled = !trying, color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
}

@Composable
private fun Failed(modifier: Modifier, again: () -> Unit) = Column(modifier, verticalArrangement = Arrangement.spacedBy(20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
    Text("Couldn't load this book.", Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted, textAlign = TextAlign.Center)
    PillButton("Try again", again, Modifier.widthIn(min = 160.dp))
}

/** What's left to do with your copy. Its status is changed on the page. */
@Composable
private fun MoreMenu(copy: ShelfRow, modifier: Modifier, open: (Over) -> Unit) {
    var shown by remember { mutableStateOf(false) }
    val done = copy.status == "finished" || copy.status == "did_not_finish"
    val menu = LocalBookMenu.current
    Box(modifier) {
        RoundButton(R.drawable.more, "More", { shown = true })
        ChoiceMenu(
            shown, { shown = false },
            listOfNotNull(
                if (done) Choice("Log progress", R.drawable.plus) { open(Over.Log) } else null,
                if (!copy.showsReview) Choice("Rate or review", R.drawable.star) { open(Over.Review) } else null,
                Choice("Edit details", R.drawable.edit) { open(Over.Details) },
                Choice("Choose cover art", R.drawable.picture) { open(Over.Cover) },
                menu?.leaveStack(copy),
                Choice("Remove from library", R.drawable.remove, danger = true, apart = true) { open(Over.Remove) },
            ),
        )
    }
}

/** Your rating and review have their place on the page once you're done with the book, or have begun one. */
internal val ShelfRow.showsReview: Boolean get() = status == "finished" || status == "did_not_finish" || rating != null || review != null
