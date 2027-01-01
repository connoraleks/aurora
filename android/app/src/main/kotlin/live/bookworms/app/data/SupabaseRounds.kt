package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import io.github.jan.supabase.postgrest.query.PostgrestRequestBuilder
import io.github.jan.supabase.postgrest.query.filter.PostgrestFilterBuilder
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import live.bookworms.rules.Person
import live.bookworms.rules.Reads
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.VoteStatus
import live.bookworms.rules.VoteTurn

/** Clubs' votes on their next book at the database: the same questions and changes as the iPhone app's. */
internal class SupabaseRounds(private val door: SupabaseDoor) : RoundsBackend {
    private val client = door.client
    private val rounds get() = client.from("book_rounds")
    private val nominations get() = client.from("round_nominations")
    private val ballots get() = client.from("round_ballots")

    @Serializable
    private data class Row(
        val id: String,
        val title: String,
        val status: String,
        @SerialName("nominations_per_member") val each: Int,
        @SerialName("winner_book_id") val winner: String? = null,
        @SerialName("closed_at") val closedAt: String? = null,
    ) {
        /** Null at a step this version doesn't know. */
        fun round() = VoteStatus.of(status)?.let { VoteRound(id, title, it, each, winner, closedAt) }
    }

    @Serializable
    private data class Nominated(
        val id: String,
        @SerialName("book_id") val bookId: String,
        @SerialName("nominated_by") val by: String? = null,
        @SerialName("from_overlap") val club: Boolean = false,
        val pitch: String? = null,
        val book: Book,
        val nominator: Nominator? = null,
    ) {
        fun nomination() = Nomination(
            id, SpaceBook(bookId, book.title, book.authors, book.coverUrl), if (by != null && nominator != null) Person(by, nominator.username, nominator.name) else null, by, club, pitch?.trim()?.ifEmpty { null },
        )
    }

    @Serializable
    private data class Book(val title: String, val authors: List<String> = emptyList(), @SerialName("cover_url") val coverUrl: String? = null)

    @Serializable
    private data class Nominator(val username: String, @SerialName("display_name") val name: String)

    @Serializable
    private data class Ballot(val ranking: List<String>)

    @Serializable
    private data class Result(
        @SerialName("nomination_id") val id: String,
        val points: Int,
        @SerialName("first_place") val firsts: Int,
        val ballots: Int,
        @SerialName("lowest_place") val lowest: Int = 0,
    )

    @Serializable
    private data class Turn(val status: String, val ballots: List<Whose> = emptyList(), val nominations: List<Put> = emptyList()) {
        @Serializable
        data class Whose(@SerialName("user_id") val id: String)

        @Serializable
        data class Put(@SerialName("from_overlap") val club: Boolean)
    }

    @Serializable
    private data class Pick(@SerialName("winner_book_id") val bookId: String? = null, val nominations: List<Id> = emptyList()) {
        @Serializable
        data class Id(val id: String)
    }

    @Serializable
    private data class Open(val id: String, @SerialName("club_id") val clubId: String, val title: String, val club: Club) {
        @Serializable
        data class Club(val name: String)
    }

    /** The latest first. */
    private suspend inline fun <reified T> latest(columns: String, most: Long, crossinline which: PostgrestFilterBuilder.() -> Unit): List<T> = door.readable(door.rows(rounds.select(Columns.raw(columns)) {
        filter { which() }
        order("created_at", Order.DESCENDING)
        limit(most)
    }.data))

    override suspend fun rounds(clubId: String): List<VoteRound> = door.signedIn { latest<Row>(Reads.ROUND_COLUMNS, MOST) { eq("club_id", clubId) }.mapNotNull { it.round() } }

    override suspend fun roundDetail(round: VoteRound): RoundDetail = door.signedIn { me ->
        coroutineScope {
            fun PostgrestRequestBuilder.its() = filter { eq("round_id", round.id) }
            val books = async {
                door.readable<Nominated>(door.rows(nominations.select(Columns.raw(Reads.NOMINATION_COLUMNS)) {
                    its()
                    order("created_at", Order.ASCENDING)
                }.data)).map { it.nomination() }
            }
            val mine = async {
                door.readable<Ballot>(door.rows(ballots.select(Columns.list("ranking")) {
                    its()
                    filter { eq("user_id", me) }
                    limit(1)
                }.data)).firstOrNull()?.ranking.orEmpty()
            }
            val its = "p_round" to JsonPrimitive(round.id)
            val voted = if (round.status == VoteStatus.Voting) door.json.parseToJsonElement(door.call("round_votes_in", its)).jsonPrimitive.intOrNull ?: 0 else 0
            val results = if (round.status == VoteStatus.Closed) door.readable<Result>(door.rows(door.call("round_results", its))).map { RoundResult(it.id, it.points, it.firsts, it.ballots, it.lowest) } else emptyList()
            RoundDetail(round, books.await(), mine.await(), voted, results)
        }
    }

    override suspend fun roundTurn(clubId: String): VoteTurn? = door.signedIn { me ->
        latest<Turn>(Reads.ROUND_TURN_COLUMNS, 1) {
            eq("club_id", clubId)
            neq("status", VoteStatus.Closed.key)
            eq("nominations.nominated_by", me)
        }.firstOrNull()?.let { turn ->
            when (VoteStatus.of(turn.status)) {
                VoteStatus.Voting -> VoteTurn(voting = true, done = turn.ballots.any { it.id == me })
                VoteStatus.Nominating -> VoteTurn(voting = false, done = turn.nominations.any { !it.club })
                VoteStatus.Closed, null -> null
            }
        }
    }

    override suspend fun lastPick(clubId: String): LastPick? = door.signedIn {
        latest<Pick>(Reads.ROUND_PICK_COLUMNS, 1) {
            eq("club_id", clubId)
            eq("status", VoteStatus.Closed.key)
        }.firstOrNull()?.let { pick -> pick.bookId?.let { LastPick(it, pick.nominations.size) } }
    }

    override suspend fun openRounds(): List<OpenRound> = door.signedIn { latest<Open>(Reads.OPEN_ROUND_COLUMNS, MOST) { eq("status", VoteStatus.Nominating.key) }.map { OpenRound(it.id, it.clubId, it.club.name, it.title) } }

    override suspend fun voteBooks(clubId: String): List<Wish> = door.signedIn { door.wishes(door.call("club_vote_books", "p_club" to JsonPrimitive(clubId))) }

    override suspend fun startRound(clubId: String, title: String, each: Int, books: List<String>) = door.signedIn {
        door.call("start_round", "p_club" to JsonPrimitive(clubId), "p_title" to JsonPrimitive(title), "p_per_member" to JsonPrimitive(each), "p_books" to buildJsonArray { books.forEach { add(it) } })
        Unit
    }

    override suspend fun advanceRound(id: String, from: VoteStatus) = door.signedIn {
        door.call("advance_round", "p_round" to JsonPrimitive(id), "p_from" to JsonPrimitive(from.key))
        Unit
    }

    override suspend fun reopenNominations(id: String) = door.signedIn {
        door.call("reopen_nominations", "p_round" to JsonPrimitive(id))
        Unit
    }

    override suspend fun cancelRound(id: String) = door.signedIn {
        door.found(rounds.delete {
            filter {
                eq("id", id)
                // What a vote decided stays.
                neq("status", VoteStatus.Closed.key)
            }
            select(Columns.list("id"))
        }.data)
    }

    override suspend fun nominate(roundId: String, bookId: String, pitch: String?) = door.signedIn {
        nominations.insert(buildJsonObject {
            put("round_id", roundId)
            put("book_id", bookId)
            put("pitch", pitch)
        })
        Unit
    }

    override suspend fun withdraw(nominationId: String) = door.signedIn {
        door.found(nominations.delete {
            filter { eq("id", nominationId) }
            select(Columns.list("id"))
        }.data)
    }

    override suspend fun castBallot(roundId: String, order: List<String>) = door.signedIn {
        ballots.upsert(buildJsonObject {
            put("round_id", roundId)
            put("ranking", buildJsonArray { order.forEach { add(it) } })
        }) { onConflict = "round_id,user_id" }
        Unit
    }

    override suspend fun nominateTop(clubId: String, count: Int) = door.signedIn {
        door.call("nominate_wishlist_overlaps", "p_club" to JsonPrimitive(clubId), "p_count" to JsonPrimitive(count))
        Unit
    }

    private companion object {
        // The iPhone app's.
        const val MOST = 20L
    }
}
