package live.bookworms.app.notifications

import java.time.Instant
import kotlinx.coroutines.flow.Flow
import live.bookworms.app.push.Alerts
import live.bookworms.rules.MeetingTimes

/** What's read in the app leaves the phone's shade too, and all of it once nothing is new. */
internal suspend fun Flow<News>.takesDown(alerts: Alerts) {
    var read = mapOf<String, Instant>()
    var unread = 0
    collect { news ->
        val now = news.rows.orEmpty().mapNotNull { row -> row.readAt?.let(MeetingTimes::moment)?.let { row.id to it } }.toMap()
        if (now != read && now.isNotEmpty()) alerts.read(now)
        if (news.badges.unread == 0 && unread > 0) alerts.readAll()
        read = now
        unread = news.badges.unread
    }
}
