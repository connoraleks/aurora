package live.bookworms.rules

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull

// What the database sends as JSON of any shape: each part is what it should be, or it isn't there.

internal val JsonElement?.text: String? get() = (this as? JsonPrimitive)?.takeIf { it.isString }?.content

/** Words there are any of. */
internal val JsonElement?.filled: String? get() = text?.takeIf { it.isNotEmpty() }
internal val JsonElement?.number: Double? get() = (this as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull
internal val JsonElement?.yes: Boolean get() = (this as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull == true
internal val JsonElement?.parts: JsonObject? get() = this as? JsonObject
internal val JsonElement?.items: List<JsonElement> get() = (this as? JsonArray).orEmpty()
