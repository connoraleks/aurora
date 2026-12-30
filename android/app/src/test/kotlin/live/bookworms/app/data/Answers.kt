package live.bookworms.app.data

import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import live.bookworms.rules.ReaderNumbers

/** What the website's own code answered for each question in shared/cases/[name].json (src/domain/shared-cases.ts). */
fun answers(name: String): List<JsonElement> =
    Json.parseToJsonElement(File(checkNotNull(System.getProperty("shared.cases")), "$name.json").readText()).jsonObject.getValue("cases").jsonArray.map { it.jsonObject.getValue("out") }

private val json = Json { ignoreUnknownKeys = true }

/** A made-up reader's books in numbers: all time, and the latest year. */
val ALL_TIME: ReaderNumbers = json.decodeFromJsonElement(answers("numbers-answer")[0])
val THIS_YEAR: ReaderNumbers = json.decodeFromJsonElement(answers("numbers-answer")[1])
