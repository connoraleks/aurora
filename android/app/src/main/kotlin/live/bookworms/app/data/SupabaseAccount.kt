@file:OptIn(SupabaseExperimental::class)

package live.bookworms.app.data

import io.github.jan.supabase.annotations.SupabaseExperimental
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.storage.storage
import java.time.Instant
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import live.bookworms.rules.NotifyCategory
import live.bookworms.rules.NotifyChannel
import live.bookworms.rules.NotifyPrefs
import live.bookworms.rules.Reads

/** Settings and your account, through Supabase and the website (AccountAPI.swift). */
internal class SupabaseAccount(private val door: SupabaseDoor, private val website: Website) : AccountBackend {
    private val client = door.client
    private val json = door.json

    override suspend fun profile(): Profile = door.signedIn { me ->
        val columns = Columns.raw("username, display_name, bio, avatar_url, favorite_genres, filter_profanity")
        val row = door.rows(client.from("profiles").select(columns) { filter { eq("id", me) } }.data).firstOrNull()
        json.decodeFromJsonElement<Profile>(row ?: throw BackendError(404, BackendError.NO_PROFILE, "No profile"))
    }

    override suspend fun saveProfile(changes: ProfileChanges) = door.signedIn { me ->
        val row = buildJsonObject {
            changes.username?.let { put("username", it) }
            changes.displayName?.let { put("display_name", it) }
            changes.bio?.let { put("bio", it.ifEmpty { null }) }
            changes.genres?.let { put("favorite_genres", JsonArray(it.map(::JsonPrimitive))) }
            changes.filterProfanity?.let { put("filter_profanity", it) }
        }
        try {
            client.from("profiles").update(row) { filter { eq("id", me) } }
        } catch (e: PostgrestRestException) {
            throw if (e.code == "23505") UsernameTaken() else e
        }
        Unit
    }

    override suspend fun settings(): AccountSettings? = door.signedIn { me ->
        door.rows(client.from("user_settings").select(Columns.raw("${Reads.SETTINGS_COLUMNS},public_page,notify,time_zone")) { filter { eq("user_id", me) } }.data)
            .firstOrNull()?.let { json.decodeFromJsonElement<AccountSettings>(it) }
    }

    override suspend fun saveSetting(column: String, value: JsonPrimitive) = door.signedIn { me -> keep(me, column, value) }

    override suspend fun saveNotify(category: NotifyCategory, channel: NotifyChannel, on: Boolean) = door.signedIn { me ->
        // All your news is in one column, so what another phone changed in it meanwhile is asked first.
        val stored = door.rows(client.from("user_settings").select(Columns.raw(NOTIFY)) { filter { eq("user_id", me) } }.data).firstOrNull()?.jsonObject?.get(NOTIFY)
        keep(me, NOTIFY, NotifyPrefs(stored).with(category, channel, on))
    }

    override suspend fun saveTimeZone(zone: String) = door.signedIn { me -> keep(me, "time_zone", JsonPrimitive(zone)) }

    private suspend fun keep(me: String, column: String, value: JsonElement) {
        val row = buildJsonObject {
            put("user_id", me)
            put(column, value)
        }
        client.from("user_settings").upsert(row) { onConflict = "user_id" }
    }

    override suspend fun myData(): ByteArray = website.file("me/export")

    override suspend fun sendFeedback(feedback: Feedback) = door.signedIn {
        val row = buildJsonObject {
            put("body", feedback.words)
            put("platform", "android")
            put("screen", feedback.screen)
            put("app_version", feedback.version)
            put("device", feedback.device)
        }
        client.from("feedback").insert(row)
        Unit
    }

    override suspend fun invitation(): Invitation = door.signedIn {
        json.decodeFromJsonElement<Invitation>(door.rows(door.call("invite_prompt_state")).first())
    }

    override suspend fun closeInvitation() = happened("invite_prompt_done_at")

    override suspend fun hadMakeItYours(): Boolean = door.signedIn { me ->
        // Without a row there was nothing to remember yet.
        door.rows(client.from("signup_answers").select(Columns.raw(MADE)) { filter { eq("user_id", me) } }.data).firstOrNull()?.jsonObject?.get(MADE)?.jsonPrimitive?.contentOrNull != null
    }

    override suspend fun sawMakeItYours() = happened(MADE)

    /** Only [column], so what you answered when you signed up stays. */
    private suspend fun happened(column: String) = door.signedIn { me ->
        val row = buildJsonObject {
            put("user_id", me)
            put(column, Instant.now().toString())
        }
        client.from("signup_answers").upsert(row) { onConflict = "user_id" }
        Unit
    }

    override suspend fun joinedWithApple(): Boolean = door.signedIn {
        val user = client.auth.currentSessionOrNull()?.user
        val ways = user?.appMetadata?.get("providers") as? JsonArray
        val apple = JsonPrimitive("apple")
        user?.identities.orEmpty().any { it.provider == "apple" } || (ways?.contains(apple) ?: (user?.appMetadata?.get("provider") == apple))
    }

    override suspend fun openReports(): Int? = door.signedIn {
        if (door.call("is_operator").trim() == "true") door.call("operator_open_report_count").trim().toInt() else null
    }

    override suspend fun deleteAccount() = door.signedIn { me ->
        // The database can't take files away. One that stays behind belongs to nobody.
        for (bucket in listOf("avatars", "covers")) {
            try {
                val pictures = client.storage.from(bucket)
                val files = pictures.list(me) { limit = 1000 }.map { "$me/${it.name}" }
                if (files.isNotEmpty()) pictures.delete(files)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
            }
        }
        door.call("delete_my_account")
        Unit
    }

    private companion object {
        /** When Make it yours was open first. */
        const val MADE = "make_it_yours_seen_at"
        const val NOTIFY = "notify"
    }
}
