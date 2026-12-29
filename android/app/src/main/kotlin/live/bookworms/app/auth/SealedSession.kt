package live.bookworms.app.auth

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.github.jan.supabase.auth.CodeVerifierCache
import io.github.jan.supabase.auth.SessionManager
import io.github.jan.supabase.auth.exception.NoSessionFoundException
import io.github.jan.supabase.auth.user.UserSession
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json

/** Where the key that seals the sign-in is kept. */
interface Keys {
    fun find(): SecretKey?
    fun make(): SecretKey
}

/** The phone's own key store: the key never leaves it, and no other app can use it. */
class PhoneKeys(private val name: String = "sign-in") : Keys {
    private val store by lazy { KeyStore.getInstance(STORE).apply { load(null) } }

    override fun find(): SecretKey? = store.getKey(name, null) as? SecretKey

    override fun make(): SecretKey = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE).apply {
        init(
            KeyGenParameterSpec.Builder(name, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
    }.generateKey()

    private companion object {
        const val STORE = "AndroidKeyStore"
    }
}

/**
 * One text on disk that only this app on this phone can read. Whatever is wrong with it (changed,
 * cut short, its key gone), it reads as nothing and is deleted: signing in again is all it costs.
 */
class SealedFile(private val file: File, private val keys: Keys) {
    private val lock = Mutex()

    /**
     * False when it can't be kept (a full phone, a key store in trouble), and then nothing older is
     * left in its place. Never throws: Supabase's library calls this where nobody would catch it.
     */
    suspend fun write(text: String): Boolean = locked {
        val saved = runCatching {
            val cipher = Cipher.getInstance(AES)
            cipher.init(Cipher.ENCRYPT_MODE, keys.find() ?: keys.make())
            file.parentFile?.mkdirs()
            val fresh = File(file.path + ".new")
            fresh.writeBytes(cipher.iv + cipher.doFinal(text.encodeToByteArray()))
            fresh.renameTo(file)
        }.getOrDefault(false)
        if (!saved) file.delete()
        saved
    }

    suspend fun read(): String? = locked {
        if (!file.exists()) return@locked null
        runCatching {
            val bytes = file.readBytes()
            val cipher = Cipher.getInstance(AES)
            cipher.init(Cipher.DECRYPT_MODE, checkNotNull(keys.find()), GCMParameterSpec(TAG_BITS, bytes, 0, IV_BYTES))
            cipher.doFinal(bytes, IV_BYTES, bytes.size - IV_BYTES).decodeToString()
        }.getOrElse {
            file.delete()
            null
        }
    }

    suspend fun delete() = locked {
        file.delete()
        Unit
    }

    private suspend fun <T> locked(work: () -> T): T = withContext(Dispatchers.IO) { lock.withLock { work() } }

    private companion object {
        const val AES = "AES/GCM/NoPadding"
        const val IV_BYTES = 12
        const val TAG_BITS = 128
    }
}

/** What the phone holds of a sign-in, whether or not the service could be asked about it yet. */
sealed interface Stored {
    data object Unread : Stored
    data object None : Stored

    /** The person signed out themselves. Until somebody signs in. */
    data object Left : Stored
    data class Session(val session: UserSession) : Stored
}

/**
 * Keeps the sign-in between launches, sealed. Once the person signed [out] it takes and gives
 * nothing until somebody [signsIn]: whatever Supabase's library was still doing with the old sign-in
 * (renewing it, reading it again because the app came to the front) would bring it back.
 */
class SealedSession(private val file: SealedFile) : SessionManager {
    private val json = Json { ignoreUnknownKeys = true }
    private val known = MutableStateFlow<Stored>(Stored.Unread)
    val stored: StateFlow<Stored> = known.asStateFlow()
    private val lock = Mutex()
    private var shut = false

    /** From when this returns, the sign-in is gone. */
    suspend fun out(): Unit = lock.withLock {
        shut = true
        file.delete()
        known.value = Stored.Left
    }

    suspend fun signsIn() = lock.withLock { shut = false }

    /** Not kept only means signing in again after the app is closed. */
    override suspend fun saveSession(session: UserSession): Unit = lock.withLock {
        if (shut) return
        file.write(json.encodeToString(session))
        known.value = Stored.Session(session)
    }

    override suspend fun loadSession(): UserSession = lock.withLock {
        if (shut) throw NoSessionFoundException()
        val session = file.read()?.let { text ->
            runCatching { json.decodeFromString<UserSession>(text) }.getOrElse {
                file.delete()
                null
            }
        }
        if (session != null) known.value = Stored.Session(session) else gone()
        session ?: throw NoSessionFoundException()
    }

    override suspend fun deleteSession() = lock.withLock {
        file.delete()
        gone()
    }

    private fun gone() {
        if (known.value != Stored.Left) known.value = Stored.None
    }
}

/**
 * The secret that lets only this app finish a sign-in it sent to the browser. On disk, because the
 * phone may close the app while the browser is open.
 */
class SealedVerifier(private val file: SealedFile) : CodeVerifierCache {
    private val onDisk = MutableStateFlow(false)

    /** Waits until one is on disk. */
    suspend fun awaitSaved() {
        onDisk.first { it }
    }

    override suspend fun saveCodeVerifier(codeVerifier: String) {
        onDisk.value = file.write(codeVerifier)
    }

    override suspend fun loadCodeVerifier(): String? = file.read()

    override suspend fun deleteCodeVerifier() {
        onDisk.value = false
        file.delete()
    }
}
