package live.bookworms.app.data

import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import io.github.jan.supabase.storage.storage
import io.ktor.http.ContentType
import java.time.ZoneId
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.put
import live.bookworms.rules.AudioChapter
import live.bookworms.rules.Percent
import live.bookworms.rules.ReadingTimer
import live.bookworms.rules.Reads
import live.bookworms.rules.ReportReason
import live.bookworms.rules.TextChapter
import live.bookworms.rules.UploadedCovers

/** Books, at the database and at the website: the same questions and changes as the iPhone app's. */
internal class SupabaseBooks(private val door: SupabaseDoor, private val website: Website) : BookBackend {
    private val client = door.client
    private val json = door.json

    // The book

    override suspend fun book(bookId: String): BookRow? = door.signedIn {
        door.rows(client.from("books").select(Columns.raw(Reads.BOOK_PAGE_COLUMNS)) { filter { eq("id", bookId) } }.data)
            .firstOrNull()?.let { json.decodeFromJsonElement<BookRow>(it) }
    }

    override suspend fun details(bookId: String): BookDetails? = door.asked { website.find("books/$bookId/details")?.let { json.decodeFromJsonElement<BookDetails>(it) } }

    override suspend fun ratings(bookId: String): BookRatings = door.asked { json.decodeFromJsonElement(website.get("books/$bookId/ratings")) }

    override suspend fun stats(zone: ZoneId): ReadingStats = door.asked { json.decodeFromJsonElement(website.get("stats", "tz" to zone.id)) }

    @Serializable
    private data class ChapterRow(val kind: String, val title: String, @SerialName("start_percent") val percent: Double = 0.0, @SerialName("start_seconds") val seconds: Double = 0.0)

    @Serializable
    private data class ChapterFacts(
        @SerialName("audio_seconds") val audioSeconds: Int? = null,
        @SerialName("text_chapters_source") val textSource: String? = null,
        @SerialName("audio_chapters_source") val audioSource: String? = null,
        @SerialName("audible_asin") val audibleAsin: String? = null,
    )

    override suspend fun chapters(bookId: String): ChapterLists = door.signedIn {
        coroutineScope {
            val list = async {
                client.from("book_chapters").select(Columns.raw("kind, title, start_percent, start_seconds")) {
                    filter { eq("book_id", bookId) }
                    order("idx", Order.ASCENDING)
                }.data
            }
            val about = async {
                client.from("books").select(Columns.raw("audio_seconds, text_chapters_source, audio_chapters_source, audible_asin")) { filter { eq("id", bookId) } }.data
            }
            val rows = door.rows(list.await()).map { json.decodeFromJsonElement<ChapterRow>(it) }
            val facts = door.rows(about.await()).firstOrNull()?.let { json.decodeFromJsonElement<ChapterFacts>(it) } ?: ChapterFacts()
            ChapterLists(
                text = rows.filter { it.kind == ChapterKind.Text.key }.map { TextChapter(it.title, it.percent) },
                audio = rows.filter { it.kind == ChapterKind.Audio.key }.map { AudioChapter(it.title, it.seconds) },
                audioSeconds = facts.audioSeconds, textSource = facts.textSource, audioSource = facts.audioSource, audibleAsin = facts.audibleAsin,
            )
        }
    }

    @Serializable
    private data class CollectsRow(
        @SerialName("collects_metron_ids") val ids: List<String> = emptyList(),
        @SerialName("collects_label") val label: String? = null,
        @SerialName("gcd_id") val gcdId: String? = null,
    )

    override suspend fun collects(bookId: String): Collects? = door.signedIn { me ->
        val row = door.rows(client.from("books").select(Columns.raw("collects_metron_ids, collects_label, gcd_id")) { filter { eq("id", bookId) } }.data)
            .firstOrNull()?.let { json.decodeFromJsonElement<CollectsRow>(it) }
        val label = row?.label?.ifEmpty { null } ?: return@signedIn null
        if (row.ids.isEmpty()) return@signedIn Collects(label, 0, 0, row.gcdId)
        val read = client.from("user_books").select(Columns.raw("book_id, books!inner(metron_id)")) {
            filter {
                eq("user_id", me)
                eq("status", "finished")
                isIn("books.metron_id", row.ids.take(300))
            }
        }
        Collects(label, row.ids.size, door.rows(read.data).size, row.gcdId)
    }

    override suspend fun readerReviews(bookId: String): List<ReaderReview> = door.signedIn { me ->
        door.rows(door.call("book_reviews", "p_book" to JsonPrimitive(bookId))).mapNotNull { door.orNothing<ReaderReview>(it) }.filter { it.user.id != me && it.saysSomething }
    }

    override suspend fun report(userId: String, reason: ReportReason, details: String?) = door.signedIn {
        try {
            client.from("reports").insert(buildJsonObject {
                put("subject_type", "user")
                put("subject_id", userId)
                put("reason", reason.key)
                put("details", details?.trim()?.take(2000)?.ifEmpty { null })
            })
        } catch (e: PostgrestRestException) {
            // The same is waiting to be looked at already.
            if (e.code != "23505") throw e
        }
        Unit
    }

    // Your reading log

    override suspend fun log(shelfId: String): List<LogEvent> = door.signedIn {
        val answer = client.from("progress_events").select(Columns.raw("id, format, percent, page, position_seconds, chapter_label, note, created_at, minutes")) {
            filter { eq("user_book_id", shelfId) }
            order("created_at", Order.DESCENDING)
            limit(50)
        }
        door.readable(door.rows(answer.data))
    }

    override suspend fun saveLog(shelfId: String, log: NewLog) = door.signedIn {
        log.copy?.let { copy ->
            change(shelfId, buildJsonObject {
                put("format", log.format)
                copy.totalPages?.let { put("total_pages", it) }
                copy.totalSeconds?.let { put("total_seconds", it) }
            })
        }
        val entry = buildJsonObject {
            put("user_book_id", shelfId)
            put("format", log.format)
            put("percent", Percent.clamp(log.percent))
            log.page?.let { put("page", it) }
            log.positionSeconds?.let { put("position_seconds", it) }
            log.chapter?.let { put("chapter_label", it.take(200)) }
            log.note?.trim()?.take(1000)?.ifEmpty { null }?.let { put("note", it) }
            put("source", "manual")
            log.minutes?.let { put("minutes", it.coerceIn(1, ReadingTimer.MAX_MINUTES)) }
        }
        client.from("progress_events").insert(entry)
        Unit
    }

    override suspend fun deleteLog(id: Long) = door.signedIn {
        client.from("progress_events").delete { filter { eq("id", id) } }
        Unit
    }

    // Your copy

    override suspend fun privateIds(): Set<String> = door.signedIn { me ->
        val answer = client.from("user_books").select(Columns.raw("id")) {
            filter {
                eq("user_id", me)
                eq("private", true)
            }
        }
        door.rows(answer.data).mapTo(mutableSetOf()) { ((it as JsonObject).getValue("id") as JsonPrimitive).content }
    }

    override suspend fun undoPoint(shelfId: String): JsonElement? = door.signedIn {
        json.parseToJsonElement(door.call("shelf_undo_point", "p_user_book" to JsonPrimitive(shelfId))).takeIf { it != JsonNull }
    }

    override suspend fun undo(shelfId: String, point: JsonElement) = door.signedIn {
        door.call("undo_shelf_move", "p_user_book" to JsonPrimitive(shelfId), "p_point" to point)
        Unit
    }

    override suspend fun setStatus(shelfId: String, status: String) = door.signedIn {
        change(shelfId, buildJsonObject {
            put("status", status)
            // Back on the list, it was never finished.
            if (status == "want_to_read") put("finished_on", JsonNull)
        })
    }

    override suspend fun finishEarlier(shelfId: String, day: String?) = door.signedIn {
        door.call("finish_book_earlier", "p_user_book" to JsonPrimitive(shelfId), "p_finished_on" to JsonPrimitive(day))
        Unit
    }

    override suspend fun saveCopy(shelfId: String, changes: List<CopyChange>) = door.signedIn {
        if (changes.isNotEmpty()) change(shelfId, JsonObject(changes.fold(emptyMap()) { all, one -> all + one.columns() }))
    }

    override suspend fun setPrivate(shelfId: String, on: Boolean) = door.signedIn { change(shelfId, buildJsonObject { put("private", on) }) }

    override suspend fun removeCopy(shelfId: String) = door.signedIn {
        client.from("user_books").delete { filter { eq("id", shelfId) } }
        Unit
    }

    /** The database says nothing when there was no such copy to change, so it's asked which one it changed. */
    private suspend fun change(shelfId: String, columns: JsonObject) {
        val changed = client.from("user_books").update(columns) {
            select(Columns.raw("id"))
            filter { eq("id", shelfId) }
        }
        if (door.rows(changed.data).isEmpty()) throw BackendError(404, BackendError.GONE, "No such copy")
    }

    // The kind of comic, and chapters

    override suspend fun addedByMe(bookId: String): Boolean = door.signedIn { door.call("book_added_by_me", "p_book" to JsonPrimitive(bookId)).trim() == "true" }

    override suspend fun setComicKind(bookId: String, kind: String) = door.signedIn {
        door.call("set_book_comic_kind", "p_book" to JsonPrimitive(bookId), "p_kind" to JsonPrimitive(kind))
        Unit
    }

    override suspend fun coverOptions(bookId: String): List<CoverOption> = door.asked { json.decodeFromJsonElement((website.get("books/$bookId/covers") as JsonObject).getValue("options")) }

    override suspend fun chooseCover(bookId: String, coverUrl: String?) = door.asked {
        try {
            website.post("books/$bookId/covers", buildJsonObject { put("coverUrl", coverUrl) })
        } catch (e: BackendError) {
            // Only for a book in your library.
            throw if (e.status == 403) BackendError(404, BackendError.GONE, "No such copy") else e
        }
        Unit
    }

    override suspend fun uploadCover(bookId: String, jpeg: ByteArray): String = door.signedIn { me ->
        val path = UploadedCovers.path(me, bookId, System.currentTimeMillis())
        client.storage.from("covers").run {
            upload(path, jpeg) { contentType = ContentType.Image.JPEG }
            publicUrl(path)
        }
    }

    override suspend fun tidyCovers() = door.signedIn { me ->
        val pictures = client.storage.from("covers")
        // The files first: one that's chosen after that is still among the used.
        val files = pictures.list(me).map { it.name }
        if (files.isNotEmpty()) {
            val shown = client.from("user_books").select(Columns.raw("cover_url")) {
                filter {
                    eq("user_id", me)
                    like("cover_url", "%/covers/$me/%")
                }
            }
            val used = door.rows(shown.data).map { ((it as JsonObject)["cover_url"] as? JsonPrimitive)?.contentOrNull }
            val stale = UploadedCovers.stale(files, used, pictures.publicUrl("$me/"))
            if (stale.isNotEmpty()) pictures.delete(stale.map { "$me/$it" })
        }
    }

    override suspend fun findAudible(bookId: String, words: String): List<AudibleEdition> = door.asked {
        val results = (website.get("books/$bookId/audible", "q" to words) as JsonObject)["results"] as JsonArray
        results.mapNotNull { door.orNothing<AudibleEdition>(it) }
    }

    override suspend fun useAudible(bookId: String, asin: String) = door.asked {
        website.post("books/$bookId/audible", buildJsonObject { put("asin", asin) })
        Unit
    }

    override suspend fun saveChapters(bookId: String, kind: ChapterKind, lines: String, totalPages: Int?, audioLength: String?): Int = door.asked {
        val list = buildJsonObject {
            put("kind", kind.key)
            put("lines", lines)
            totalPages?.let { put("totalPages", it) }
            audioLength?.let { put("audioLength", it) }
        }
        val answer = website.post("books/$bookId/chapters", list) as? JsonObject
        (answer?.get("saved") as? JsonPrimitive)?.content?.toIntOrNull() ?: 0
    }

    // The timer

    @Serializable
    private data class TimerRow(
        @SerialName("user_book_id") val shelfId: String,
        @SerialName("started_at") val startedAt: String,
        @SerialName("paused_at") val pausedAt: String? = null,
        @SerialName("paused_seconds") val pausedSeconds: Int = 0,
        @SerialName("user_book") val copy: Copy,
    ) {
        @Serializable
        data class Copy(@SerialName("book_id") val bookId: String, val book: Book)

        @Serializable
        data class Book(val title: String, val authors: List<String> = emptyList())
    }

    override suspend fun timer(): RunningTimer? = door.signedIn {
        door.rows(client.from("reading_timers").select(Columns.raw(Reads.READING_TIMER_COLUMNS)) { limit(1) }.data).firstOrNull()?.let {
            val row = json.decodeFromJsonElement<TimerRow>(it)
            RunningTimer(row.shelfId, row.copy.bookId, row.copy.book.title, row.copy.book.authors.firstOrNull(), row.startedAt, row.pausedAt, row.pausedSeconds)
        }
    }

    override suspend fun startTimer(shelfId: String) = door.signedIn {
        door.call("start_reading_timer", "p_user_book" to JsonPrimitive(shelfId))
        Unit
    }

    override suspend fun pauseTimer() = door.signedIn {
        door.call("pause_reading_timer")
        Unit
    }

    override suspend fun resumeTimer() = door.signedIn {
        door.call("resume_reading_timer")
        Unit
    }

    override suspend fun discardTimer() = door.signedIn { me ->
        client.from("reading_timers").delete { filter { eq("user_id", me) } }
        Unit
    }

    // What plays when you finish

    override suspend fun finishMoment(): String? = door.signedIn { me ->
        val row = door.rows(client.from("user_settings").select(Columns.raw("finish_moment")) { filter { eq("user_id", me) } }.data).firstOrNull() as? JsonObject
        (row?.get("finish_moment") as? JsonPrimitive)?.takeIf { it.isString }?.content
    }

    override suspend fun saveFinishMoment(key: String) = door.signedIn { me ->
        client.from("user_settings").upsert(buildJsonObject {
            put("user_id", me)
            put("finish_moment", key)
        }) { onConflict = "user_id" }
        Unit
    }
}
