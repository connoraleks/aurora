package live.bookworms.app.data

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import live.bookworms.rules.AppVersions

/** What's new, from the website, which has it for all of its apps. */
internal class SupabaseNews(private val door: SupabaseDoor, private val website: Website) : NewsBackend {
    override suspend fun news(): WhatsNew {
        val answer = website.get("whats-new", "platform" to "android") as? JsonObject
        return WhatsNew(door.readable((answer?.get("releases") as? JsonArray) ?: JsonArray(emptyList())), (answer?.get("joinedAt") as? JsonPrimitive)?.contentOrNull)
    }

    override suspend fun newestApp(): AppVersions.Latest? =
        (website.get("app-version") as? JsonObject)?.get("android")?.let { door.orNothing<Version>(it) }?.run { AppVersions.Latest(version, oldest, url) }

    @Serializable
    private class Version(val version: String? = null, val oldest: String? = null, val url: String)
}
