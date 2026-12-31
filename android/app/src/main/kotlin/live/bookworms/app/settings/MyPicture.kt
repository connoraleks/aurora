package live.bookworms.app.settings

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.OwnPicture
import live.bookworms.app.design.PickedPhoto
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ProfilePicture
import live.bookworms.rules.ReadyPicture

/**
 * Keeps your picture. A drawing or your bookplate becomes an image first, as every app shows any
 * photo. [told] gets its address and the file, or null for none, so that it's the new one everywhere at once.
 * Whatever goes wrong comes out as a [BackendError].
 */
class MyPicture(
    private val backend: Backend, private val ready: suspend (ReadyPicture) -> ByteArray, private val plate: suspend (Bookplate) -> ByteArray,
    private val now: () -> Long = System::currentTimeMillis, private val told: suspend (url: String?, file: OwnPicture?) -> Unit,
) {
    private val saves = MutableStateFlow(0)
    private val turn = Mutex()

    /** How often it was changed: whoever shows your page asks for it again. */
    val saved: StateFlow<Int> = saves.asStateFlow()

    /** What it is on your account. */
    suspend fun kind(): ProfilePicture = ProfilePicture.of(backend.me()?.avatarUrl)

    suspend fun keep(picture: ReadyPicture) = keep(OwnPicture(ProfilePicture.fileName(picture, now()), ready(picture)))

    suspend fun keep(plate: Bookplate) = keep(OwnPicture(ProfilePicture.plateFileName(now()), plate(plate)))

    suspend fun keep(photo: PickedPhoto) = keep(OwnPicture(ProfilePicture.photoFileName(now()), photo.jpeg, "image/jpeg"))

    /** The first letter of your name stands there again. */
    suspend fun remove() = keep(null)

    /** One after the other: each takes the files of the one before away. */
    private suspend fun keep(file: OwnPicture?) = turn.withLock {
        val address = try {
            backend.setAvatar(file)
        } catch (e: BackendError) {
            if (!e.isUnsure) throw e
            // It may be yours all the same.
            val there = try {
                backend.profile().avatarUrl
            } catch (_: BackendError) {
                throw e
            }
            if (there?.substringAfterLast('/') != file?.name) throw e
            there
        }
        told(address, file)
        saves.update { it + 1 }
    }
}
