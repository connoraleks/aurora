package live.bookworms.app.notifications

import kotlinx.serialization.json.Json
import live.bookworms.app.data.FakeBackend
import live.bookworms.rules.Notification

/** Something new, an hour before noon unless it says when. */
internal fun news(id: String, kind: String, data: String = "{}", at: String = "2026-12-31T11:00:00+00:00", club: String? = null, subject: String? = null, read: Boolean = false) =
    Notification(id, kind, club, subject, Json.parseToJsonElement(data), at, at, if (read) "2026-12-31T11:30:00+00:00" else null)

/** Five that are new, of Ana, Leo and your club, and two you read. */
internal fun FakeBackend.withNews() = apply {
    notifications = listOf(
        news("n-reply", "reply", """{"actor_ids":["ana"],"actor_name":"Ana Reyes","book_title":"The Salt Road","club_book_id":"cb-salt","comment_id":"c-1","snippet":"The storm is the best part."}""", "2026-12-31T11:55:00+00:00", "tide"),
        news("n-cheer", "cheer", """{"actor_ids":["leo","ana"],"actor_name":"Leo Park","emoji":"fire","book_title":"Emma"}""", "2026-12-31T10:00:00+00:00"),
        news("n-asks", "friend_request", """{"actor_ids":["mia"],"actor_name":"Mia Chen"}""", "2026-12-31T09:00:00+00:00"),
        news("n-note", "recommendation", """{"actor_ids":["ana"],"actor_name":"Ana Reyes","book_title":"Kindred","book_id":"b-kindred","snippet":"For your next long weekend."}""", "2026-12-30T12:00:00+00:00"),
        news("n-poll", "poll", """{"actor_ids":["ana"],"actor_name":"Ana Reyes","club_name":"Tidewater","question":"Where do we meet?"}""", "2026-12-29T12:00:00+00:00", "tide"),
        news("n-meets", "meeting_new", """{"actor_ids":["ana"],"club_name":"Tidewater","title":"Chapters 1 to 9","meeting_id":"m-1","starts_at":"2027-01-07T19:00:00+00:00","timezone":"UTC"}""", "2026-12-20T12:00:00+00:00", "tide", read = true),
        news("n-gone", "friend_accepted", """{"actor_ids":["leo"],"actor_name":"Leo Park","username":"leo_reads"}""", "2026-11-20T12:00:00+00:00", read = true),
    )
}
