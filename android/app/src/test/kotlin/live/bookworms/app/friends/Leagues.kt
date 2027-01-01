package live.bookworms.app.friends

import java.time.Duration
import live.bookworms.app.data.DuelWith
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.LeaguePlace
import live.bookworms.app.data.ME
import live.bookworms.rules.Duel
import live.bookworms.rules.DuelMetric
import live.bookworms.rules.DuelStatus
import live.bookworms.rules.LeagueRow

/** A week that began on [start]: Monday, December 28 is this one's. */
fun FakeBackend.week(who: String, points: Int, rank: Int, finishes: Int = 0, days: Int = 4, daysRank: Int = rank, start: String = "2026-12-28") =
    LeaguePlace(LeagueRow(start, who, points - 50 * finishes, finishes, days, points, rank, daysRank), if (who == ME) you else somebody(who))

/** One of yours with somebody, as the database has it. A race has a [book]. */
fun FakeBackend.duel(id: String, with: String, metric: DuelMetric = DuelMetric.Pages, status: DuelStatus = DuelStatus.Active, mine: Double? = 40.0, theirs: Double? = 120.0, byThem: Boolean = false, winner: String? = null, days: Int = 7) =
    DuelWith(
        Duel(
            id, if (byThem) with else ME, if (byThem) ME else with, metric, SALT.id.takeIf { metric == DuelMetric.Finish }, days.takeIf { metric != DuelMetric.Finish }, status,
            "${itIs + Duration.ofDays(3)}".takeIf { metric != DuelMetric.Finish && status != DuelStatus.Pending }, if (byThem) theirs else mine, if (byThem) mine else theirs, winner,
        ),
        somebody(with), SALT.takeIf { metric == DuelMetric.Finish },
    )

/** You and two friends are in it. This week Ana leads, and last week you did. She challenges you, you race Leo, and you've won one. */
fun FakeBackend.withLeague() = apply {
    withPeople()
    itIs = NOON
    leagueJoined = true
    leagues = mapOf(
        0 to listOf(week("ana", 390, 1, finishes = 1, days = 3, daysRank = 2), week(ME, 120, 2, days = 4, daysRank = 1), week("leo", 0, 3, days = 0)),
        1 to listOf(week(ME, 640, 1, finishes = 2, days = 7, start = "2026-12-21"), week("leo", 200, 2, start = "2026-12-21"), week("ana", 35, 3, days = 1, start = "2026-12-21")),
    )
    duels = listOf(
        duel("d-asks", "ana", DuelMetric.Days, DuelStatus.Pending, null, null, byThem = true, days = 14),
        duel("d-race", "leo", DuelMetric.Finish, mine = 62.0, theirs = 40.0),
        duel("d-won", "ana", status = DuelStatus.Finished, mine = 410.0, theirs = 300.0, winner = ME),
    )
}
