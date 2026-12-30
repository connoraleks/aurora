package live.bookworms.rules

import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.fail

/** The questions and the website's answers in shared/cases/[name].json (src/domain/shared-cases.ts). */
fun cases(name: String): List<Pair<JsonElement, JsonElement>> {
    val file = File(checkNotNull(System.getProperty("shared.cases")), "$name.json")
    val all = Json.parseToJsonElement(file.readText()).jsonObject.getValue("cases").jsonArray
    check(all.isNotEmpty()) { "$file asks nothing" }
    return all.map { it.jsonObject.getValue("in") to it.jsonObject.getValue("out") }
}

/** Asks [answer] everything the website was asked, and names each question it answers differently. */
inline fun <reified I, reified O> replay(name: String, answer: (I) -> O) {
    val wrong = cases(name).mapNotNull { (question, expected) ->
        val website = Json.decodeFromJsonElement<O>(expected)
        val android = answer(Json.decodeFromJsonElement<I>(question))
        if (website == android) null else "$question\n    website: $website\n    Android: $android"
    }
    if (wrong.isNotEmpty()) fail("$name: ${wrong.size} answers differ\n  ${wrong.joinToString("\n  ")}")
}

/** What the website has under each name, for questions that only name it. */
inline fun <reified T> known(name: String): Map<String, T> = cases(name).associate { (asked, has) -> Json.decodeFromJsonElement<String>(asked) to Json.decodeFromJsonElement<T>(has) }
