package live.bookworms.rules

/** Which version of the app is newer (src/domain/app-update.ts, AppUpdate on the iPhone). */
object AppVersions {
    /** The newest [version] that can be had, if there is one, and the [oldest] that still works. */
    data class Latest(val version: String?, val oldest: String?, val url: String)

    /** Above 0 when [a] is newer. "1.1" is "1.1.0". */
    fun compare(a: String, b: String): Int {
        val (x, y) = listOf(a, b).map { version -> version.split('.').map { it.toIntOrNull() ?: 0 } }
        return (0 until maxOf(x.size, y.size)).map { (x.getOrElse(it) { 0 }).compareTo(y.getOrElse(it) { 0 }) }.firstOrNull { it != 0 } ?: 0
    }

    /** What to update to, if anything. A build that isn't from a store has no [installed] version, and is never told. */
    fun newer(latest: Latest, installed: String?): String? = latest.version?.takeIf { installed != null && compare(it, installed) > 0 }

    /** Things in it no longer work. With nothing newer to get, there's no use in saying so. */
    fun tooOld(latest: Latest, installed: String?): Boolean = newer(latest, installed) != null && latest.oldest != null && compare(latest.oldest, installed!!) > 0
}
