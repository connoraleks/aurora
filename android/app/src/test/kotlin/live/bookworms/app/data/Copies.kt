package live.bookworms.app.data

import java.io.File
import kotlinx.coroutines.Dispatchers
import org.robolectric.RuntimeEnvironment

/**
 * What the phone keeps, read and written right where it's asked for. On a thread of its own, as in
 * the app, nobody could wait for it, and a test on a busy machine would look before it's there.
 */
fun copiesIn(folder: File) = SavedCopies(folder, Dispatchers.Unconfined)

fun copiesHere() = copiesIn(File(RuntimeEnvironment.getApplication().cacheDir, "copies"))
