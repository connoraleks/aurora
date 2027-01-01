package live.bookworms.app.clubs

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardCapitalization
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Club
import live.bookworms.app.data.RoundsBackend
import live.bookworms.app.data.Wish
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Lines
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.PickBookSheet
import live.bookworms.app.library.Pickers
import live.bookworms.app.library.unlessOffline
import live.bookworms.app.search.PickedBook

/** Puts a book into the vote, and says why (BookSearchSheet on the iPhone). What the club wants to read comes first. */
@Composable
internal fun NominateSheet(roundId: String, model: VoteModel, club: Club, vote: KnownVote, pickers: Pickers, close: () -> Unit) {
    val why = rememberTextFieldState()
    val saving = rememberSaving("nominate a book")
    val failed = (saving.answer as? Outcome.Failed)?.words
    val long = why.tooLong(RoundsBackend.LONGEST_PITCH)
    PickBookSheet(
        "Nominate a book", "Search for a book", pickers, saving, model.notes::show, close, unsaved = why.text.isNotBlank(),
        first = if (vote.wishes.isEmpty()) null else ({
            TitledCard("Choose from your wishlists") { FormPart(wrong = failed) { Wanted(vote, club, null, saving.busy) { wish -> saving.run { model.nominate(roundId, wish) } } } }
        }),
    ) { picked ->
        LaunchedEffect(picked) { if (!saving.busy) saving.told() }
        PickedBook(picked)
        FormPart(wrong = long ?: failed) { GlassField(why, "Why this one? (optional)", lines = 6, wrong = long != null, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences)) }
        PillButton("Nominate", {
            saving.run {
                try {
                    model.nominate(roundId, pickers.adding.inClub(picked).id, "${why.text}")
                } catch (e: BackendError) {
                    Outcome.Failed("Couldn't nominate that book. Try again.".unlessOffline(e))
                }
            }
        }, Modifier.fillMaxWidth(), enabled = long == null, working = saving.busy)
    }
}

/** What the wishlists have for the vote, each to be [put] forward with a tap, while you may. */
@Composable
internal fun Wanted(vote: KnownVote, club: Club, open: ((bookId: String) -> Unit)?, busy: Boolean, put: ((Wish) -> Unit)?) = Lines(vote.wishes, { it.key }) { wish ->
    Ending(put?.let { { SmallPill("Nominate", { it(wish) }, says = "Nominate ${wish.book.title}", enabled = !busy) } }) { WishedBook(wish, club, vote.lists.size, it, open = open) }
}

/** With why it's there, when it's on more than one list. */
internal suspend fun VoteModel.nominate(roundId: String, wish: Wish) = nominate(roundId, wish.book.id, if (wish.wantedBy.size > 1) "On ${wish.wantedBy.size} wishlists" else null)
