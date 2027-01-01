package live.bookworms.app.book

import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import live.bookworms.app.R
import live.bookworms.app.data.LogEvent
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.friends.Offers
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.TitledCard
import live.bookworms.app.library.LocalBookMenu
import live.bookworms.rules.FinishPlans

/** Everything else about your copy, a row each. What was [saved] from it, and sent with it, comes first. Whether friends can borrow it is under [lend]. */
@Composable
internal fun MoreCard(state: BookState, copy: ShelfRow, offers: Offers?, saved: @Composable () -> Unit, setPrivate: (Boolean) -> Unit, setShield: (Boolean) -> Unit, deleteLog: (LogEvent) -> Unit, openChapters: () -> Unit, finishBy: () -> Unit, tags: TagMoves?, lend: @Composable () -> Unit, say: (String) -> Unit, modifier: Modifier = Modifier) = TitledCard("More", modifier) {
    Column {
        RowDivider()
        saved()
        RowDivider()
        ActionRow(R.drawable.list, "Chapters", "Pages and audio", onClick = openChapters)
        RowDivider()
        // Until yours are known, none can be said.
        if (tags != null) {
            TagsRow(tags)
            RowDivider()
        }
        LocalBookMenu.current?.shelves?.let { moves ->
            moves.all?.let {
                ShelvesRow(copy, moves, it)
                RowDivider()
            }
        }
        state.finish?.let { now ->
            ActionRow(R.drawable.flag, "Finish by", now.own?.let { FinishPlans.date(it.finishBy, now.today) } ?: "Pick a day", onClick = finishBy)
            RowDivider()
        }
        SwitchRow(
            "Private",
            when (state.private) {
                true -> "On. Only you see this book: friends, clubs, feeds and pictures don't. It still counts in your stats."
                false -> "Off. Friends and clubmates who can see your library see this book."
                null -> null // Not known yet, so nothing is said or can be changed.
            },
            state.private == true, setPrivate, icon = R.drawable.lock, enabled = state.private != null,
        )
        RowDivider()
        lend()
        SwitchRow(
            "Spoiler shield",
            if (copy.spoilerShield) "On. Club discussion past your place stays hidden." else "Off. You see all club discussion, even what's ahead.",
            copy.spoilerShield, setShield, icon = R.drawable.shield,
        )
        RowDivider()
        if (copy.status != "want_to_read" && (state.copies != null || offers != null)) {
            GetACopyRow(state.copies, offers, say)
            RowDivider()
        }
        ReadingLog(state.log, copy.startedOn, state.today, deleteLog)
    }
}

/** For a book that isn't in your library. */
@Composable
internal fun MoreCard(saved: @Composable () -> Unit, modifier: Modifier = Modifier) = TitledCard("More", modifier) {
    Column {
        RowDivider()
        saved()
    }
}
