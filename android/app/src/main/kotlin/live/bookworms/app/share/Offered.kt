package live.bookworms.app.share

import androidx.annotation.DrawableRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.keptAsText
import live.bookworms.rules.Counted
import live.bookworms.rules.Moment
import live.bookworms.rules.MonthWraps
import live.bookworms.rules.ReadingPicture
import live.bookworms.rules.SharePictures

/** Today's bookmark, the stack, the top shelf, the streak, the year and a month as pictures, each once there's something to draw ("Share as a picture" in the iPhone's Stats). */
@Composable
fun SharePicturesCard(stats: ReadingStats, studio: PictureStudio, months: MonthWrapModel) {
    var picture by rememberSaveable(stateSaver = keptAsText<Moment?>()) { mutableStateOf(null) }
    var wrapping by rememberSaveable { mutableStateOf(false) }
    val offered = SharePictures.offered(stats.today, stats.lastSevenDays.lastOrNull(), stats.streaks.current, Counted(stats.year.activeDays, stats.year.booksFinished), Counted(stats.allTime.activeDays, stats.allTime.booksFinished))
    // Which months have anything is the sheet's to find out.
    val hasMonths = stats.hasActivity || stats.allTime.booksFinished > 0
    if (offered.isNotEmpty() || hasMonths) TitledCard("Share as a picture") {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            for (moment in offered) SmallPill(moment.label, { picture = moment }, icon = moment.icon)
            if (hasMonths) SmallPill(MonthWraps.TITLE, { wrapping = true }, icon = R.drawable.calendar)
        }
        Text("For your story or a group chat. It doesn't name you.", color = Theme.colors.inkMuted, style = Theme.footnote)
    }
    // Outside the card: what's on show stays when your stats come back with less to offer.
    picture?.let { SharePictureSheet(it, studio) { picture = null } }
    if (wrapping) MonthWrapSheet(months, studio) { wrapping = false }
}

@get:DrawableRes
private val Moment.icon: Int get() = when (this) {
    is Moment.Finished, is Moment.Year -> R.drawable.book
    is Moment.Streak -> R.drawable.flame
    is Moment.YearColor -> R.drawable.squares
    is Moment.Month -> R.drawable.calendar
    is Moment.Quote -> R.drawable.quote
    is Moment.Reading -> when (picture) {
        ReadingPicture.Bookmark -> R.drawable.bookmark
        ReadingPicture.Stack -> R.drawable.stack
        ReadingPicture.TopShelf -> R.drawable.shelves
    }
}
