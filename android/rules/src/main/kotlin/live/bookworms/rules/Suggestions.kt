package live.bookworms.rules

/** Why somebody is suggested as a friend (src/domain/friend-suggestions.ts). Who is, the database decides. */
enum class SuggestionReason(val key: String) {
    InvitedYou("invited_you"), JoinedFromYou("joined_from_you"), Club("club"), Mutual("mutual");

    val action: String get() = if (this == InvitedYou) "Add back" else "Add"

    fun label(club: String?, mutual: Int): String = when (this) {
        InvitedYou -> "Invited you"
        JoinedFromYou -> "Joined from your invite"
        Club -> if (club.isNullOrEmpty()) "In one of your clubs" else "In $club"
        Mutual -> if (mutual < 1) "Friend of a friend" else "${Words.counted(mutual, "friend")} in common"
    }

    companion object {
        fun of(key: String): SuggestionReason? = entries.find { it.key == key }
    }
}
