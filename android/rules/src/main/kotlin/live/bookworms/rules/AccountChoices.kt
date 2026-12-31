package live.bookworms.rules

import java.util.Locale

/** One answer to a question in Settings. [key] is the account's word for it, null when none is kept. */
interface AccountChoice {
    val key: String?
    val label: String
}

/** "I usually read": what a new book in your library starts as. */
enum class UsualFormat(override val key: String?, override val label: String) : AccountChoice {
    Mix(null, "A mix"),
    Paper("physical", "Paper"),
    Ebook("ebook", "Ebook"),
    Audiobook("audiobook", "Audiobook"),
    ;

    companion object {
        fun of(key: String?) = entries.kept(key) ?: Mix
    }
}

enum class ProgressUnit(override val key: String, override val label: String) : AccountChoice {
    Pages("page", "Pages"),
    Percent("percent", "Percent"),
    ;

    companion object {
        fun of(key: String?) = entries.kept(key) ?: Pages
    }
}

enum class IconSize(override val key: String, override val label: String) : AccountChoice {
    Standard("standard", "Standard"),
    Large("large", "Large"),
    ;

    companion object {
        fun of(key: String?) = entries.kept(key) ?: Standard
    }
}

/** "Who can see my reading". [audience] is who that is, said of something that follows it. */
enum class WhoSees(override val key: String, override val label: String, val hint: String, val audience: String) : AccountChoice {
    Everyone("everyone", "Anyone on Book Worms", "Anyone signed in can see your library, progress, goal and reviews.", "Everyone on Book Worms"),
    FriendsAndClubs("friends_and_clubs", "Friends and clubmates", "Friends and people in your clubs can see your library, progress, goal and reviews.", "Friends and clubmates"),
    Friends("friends", "Friends only", "Only friends see your library. Clubmates won't see your progress.", "Friends"),
    OnlyMe("only_me", "Only me", "Your library and progress stay private, even from your clubs.", "Only me"),
    ;

    companion object {
        fun of(key: String?) = entries.kept(key) ?: FriendsAndClubs
    }
}

/** "Friend requests and club invites from". */
enum class RequestsFrom(override val key: String, override val label: String) : AccountChoice {
    Anyone("everyone", "Anyone"),
    Clubmates("clubmates", "People in my clubs"),
    Nobody("nobody", "Nobody"),
    ;

    companion object {
        fun of(key: String?) = entries.kept(key) ?: Anyone
    }
}

/** "Who can message me". */
enum class MessagesFrom(override val key: String, override val label: String) : AccountChoice {
    Friends("friends", "Friends"),
    NoOne("nobody", "No one"),
    ;

    companion object {
        const val HINT = "Only friends can ever message you. No one also stops you from writing to them. Your clubs' chats aren't affected."

        fun of(key: String?) = entries.kept(key) ?: Friends
    }
}

/** Who can open one of your own shelves (src/domain/shelves.ts). */
enum class ShelfAudience(override val key: String, override val label: String, val hint: String) : AccountChoice {
    Library("library", "Same as my library", "Whoever can see your library can open this shelf."),
    Private("private", "Only me", "Nobody else can open it, and it can't be shared."),
    Link("link", "Anyone with the link", "It also opens without an account: its name, your notes and the books. Never a private book."),
    ;

    /** With who that is, for the one that follows your library. */
    fun said(library: WhoSees): String = if (this == Library) "$label (${library.audience.lowercase(Locale.ROOT)})" else label

    companion object {
        fun of(key: String?) = entries.kept(key) ?: Library
    }
}

/** Under "Picked for you each week" (src/domain/settings.ts). */
const val WEEKLY_PICKS_HINT =
    "Claude, an AI model made by Anthropic, picks books for Discover from your library (titles, authors, ratings and moods) and what you told Discover. " +
        "Never your name or email. Switch it off and nothing is sent, and your current list is removed."

private fun <T : AccountChoice> List<T>.kept(key: String?): T? = firstOrNull { it.key == key }

/** The genres on your profile (src/domain/settings.ts). */
object FavoriteGenres {
    const val MOST = 12
    private const val LONGEST = 32

    val SUGGESTED = listOf(
        "Fantasy", "Science fiction", "Mystery", "Thriller", "Romance", "Literary fiction",
        "Historical fiction", "Horror", "Nonfiction", "Memoir", "Graphic novels", "Poetry",
    )

    /** As they are kept: no spaces around them, each once, and only so many. */
    fun of(typed: List<String>): List<String> = typed
        .map { Words.oneLine(it).take(LONGEST) }
        .filter { it.isNotEmpty() }
        .distinctBy { it.lowercase(Locale.ROOT) }
        .take(MOST)
        .map { it.take(1).uppercase(Locale.ROOT) + it.drop(1) }

    /** [all] with this one, or without it when it's there. */
    fun picking(all: List<String>, genre: String): List<String> = all.filterNot { it.equals(genre, ignoreCase = true) }.let { if (it.size < all.size) it else of(all + genre) }

    /** [all] with one of your own words. Null when it can't be added: it's nothing, or there's no room. */
    fun adding(all: List<String>, typed: String): List<String>? {
        val genre = of(listOf(typed)).firstOrNull() ?: return null
        if (all.any { it.equals(genre, ignoreCase = true) }) return all
        return if (all.size >= MOST) null else of(all + genre)
    }
}
