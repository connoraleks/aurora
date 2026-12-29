package live.bookworms.app.importing

import androidx.compose.runtime.getValue
import live.bookworms.app.data.ImportCount
import live.bookworms.app.data.ImportSource
import live.bookworms.rules.Words

/** What's said about where the file comes from, and how an import went (ImportBooksView on the iPhone). */
internal object ImportWords {
    fun steps(source: ImportSource): List<String> = when (source) {
        ImportSource.Goodreads -> listOf(
            "On goodreads.com, open My Books, then Import and export (at the bottom of the left column).",
            "Tap Export Library and wait for the link, then download the file.",
            "Choose that file here. It's in your Downloads.",
        )
        ImportSource.StoryGraph -> listOf(
            "On app.thestorygraph.com, open your profile menu and tap Manage Account.",
            "Near the bottom, tap Export StoryGraph Library and generate the export.",
            "When the file is ready, download it, then choose it here.",
        )
        ImportSource.Hardcover -> listOf(
            "Sign in at hardcover.app and open your account's Exports page.",
            "Tap CSV Export, then Generate Export.",
            "When the export is ready, download the file, then choose it here.",
        )
        ImportSource.Audible -> listOf(
            "Open Amazon's Request your data page, signed in to the Amazon account you use for Audible.",
            "Pick Audible, tap Submit Request, then confirm with the link Amazon emails you.",
            "Amazon sends your Audible data, usually within a day or two. Download the file it sends (Audible.zip, or File_000) and choose it here. No need to unzip it.",
        )
    }

    fun note(source: ImportSource): String = when (source) {
        ImportSource.Goodreads -> "Goodreads only exports from its website. In your browser's menu, turn on Desktop site if the link is missing."
        ImportSource.StoryGraph -> "The file has your ratings, reviews, tags, moods and every date you read."
        ImportSource.Hardcover -> "The file has your ratings, reviews, lists and every date you read. We never ask for your Hardcover password or API key."
        ImportSource.Audible -> "Finished books come in as read with the day you finished, books you listened to lately as reading, and the rest as want to read. Everything also goes on an “Audible library” shelf. We never ask for your Amazon password."
    }

    fun site(source: ImportSource): String = when (source) {
        ImportSource.Goodreads -> "https://www.goodreads.com/review/import"
        ImportSource.StoryGraph -> "https://app.thestorygraph.com"
        ImportSource.Hardcover -> "https://hardcover.app/account/exports"
        ImportSource.Audible -> "https://www.amazon.com/hz/privacy-central/data-requests/preview.html"
    }

    fun siteLabel(source: ImportSource): String = if (source == ImportSource.Audible) "Open Request your data" else "Open ${source.label}"

    fun added(count: ImportCount): String = buildString {
        append(Words.counted(count.added, "new book"), " added")
        if (count.merged > 0) append(", ${Words.formatCount(count.merged)} you already had ${if (count.merged == 1) "was" else "were"} filled in")
        append(".")
    }

    /** On its page, under the matches to check. */
    fun done(count: ImportCount): String = buildString {
        append(added(count))
        if (count.unsure > 0) append(" ${Words.formatCount(count.unsure)} matched by title. Check ${if (count.unsure == 1) "it" else "them"} above.")
        if (count.failed > 0) append(" ${Words.formatCount(count.failed)} couldn't be saved; import the file again to retry ${if (count.failed == 1) "it" else "them"}.")
    }
}
