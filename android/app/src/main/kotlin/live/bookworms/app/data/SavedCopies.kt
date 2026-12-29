package live.bookworms.app.data

import java.io.File
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
import kotlinx.serialization.json.Json

/**
 * What was last loaded, kept on the phone so the app opens with it before anything answers. One
 * folder for each account, and all of it goes when somebody signs out. [root] is a folder of its
 * own that Android never backs up.
 */
class SavedCopies(private val root: File) {
    private val json = Json { ignoreUnknownKeys = true }
    private val lock = Mutex()

    private fun safe(text: String) = text.replace(Regex("[^A-Za-z0-9-]"), "_")
    private fun file(userId: String, name: String) = root.resolve(safe(userId)).resolve(safe(name) + ".json")

    suspend fun <T> read(userId: String, name: String, of: KSerializer<T>): T? = locked {
        runCatching { json.decodeFromString(of, file(userId, name).readText()) }.getOrNull()
    }

    /** A copy that can't be written (a full phone) is only a copy: nothing fails over it. */
    suspend fun <T> write(userId: String, name: String, of: KSerializer<T>, value: T) = locked {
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
    suspend fun remove(userId: String, name: String) = locked {
        file(userId, name).delete()
        Unit
    }

    suspend fun clear() = locked {
        root.deleteRecursively()
        Unit
    }

    /**
     * One at a time, in the order they were asked for: the wait is before going to another thread, so
     * the last save is the one that stays. Whoever was stopped while waiting does nothing: signing
     * out stops everything, then clears.
     */
    private suspend fun <T> locked(work: () -> T): T = lock.withLock {
        withContext(Dispatchers.IO) {
            ensureActive()
            work()
        }
    }
}
