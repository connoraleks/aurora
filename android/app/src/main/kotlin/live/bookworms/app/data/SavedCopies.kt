package live.bookworms.app.data

import java.io.File
import java.io.IOException
import kotlin.coroutines.CoroutineContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
import kotlinx.serialization.json.Json

/**
 * What was last loaded, kept on the phone so the app opens with it before anything answers. One
 * folder for each account, and all of it goes when somebody signs out. [root] is a folder of its
 * own that Android never backs up.
 */
class SavedCopies(
    private val root: File,
    /** Where files are read and written, one at a time. */
    private val turns: CoroutineContext = Dispatchers.IO.limitedParallelism(1),
) {
    private val json = Json { ignoreUnknownKeys = true }

    /** A lock would do too, but then a save ends only once whoever asked for it has time again. */

    private fun safe(text: String) = text.replace(Regex("[^A-Za-z0-9-]"), "_")
    private fun file(userId: String, name: String) = root.resolve(safe(userId)).resolve(safe(name) + ".json")

    suspend fun <T> read(userId: String, name: String, of: KSerializer<T>): T? = inTurn {
        runCatching { json.decodeFromString(of, file(userId, name).readText()) }.getOrNull()
    }

    /** A copy that can't be written (a full phone) is only a copy: nothing fails over it. */
    suspend fun <T> write(userId: String, name: String, of: KSerializer<T>, value: T) = inTurn {
        try {
            val file = file(userId, name)
            file.parentFile?.mkdirs()
            val fresh = File(file.path + ".new")
            fresh.writeText(json.encodeToString(of, value))
            fresh.renameTo(file)
        } catch (_: IOException) {
        }
        Unit
    }

    /** For what turned out not to be known anymore. */
    suspend fun remove(userId: String, name: String) = inTurn {
        file(userId, name).delete()
        Unit
    }

    /** What's there whose name begins with [start], each to be read or removed by what this calls it. */
    suspend fun names(userId: String, start: String): List<String> = inTurn {
        root.resolve(safe(userId)).list().orEmpty().filter { it.startsWith(safe(start)) && it.endsWith(".json") }.map { it.removeSuffix(".json") }
    }

    suspend fun clear() = inTurn {
        root.deleteRecursively()
        Unit
    }

    /**
     * One at a time, in the order they were asked for, so the last save is the one that stays. Whoever
     * was stopped while waiting does nothing: signing out stops everything, then clears.
     */
    private suspend fun <T> inTurn(work: () -> T): T = withContext(turns) {
        ensureActive()
        work()
    }
}
