package live.bookworms.app.auth

import io.github.jan.supabase.auth.exception.NoSessionFoundException
import io.github.jan.supabase.auth.user.UserInfo
import io.github.jan.supabase.auth.user.UserSession
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** A phone's key store, as far as the sealed files need one. */
class TestKeys : Keys {
    var key: SecretKey? = null
    override fun find(): SecretKey? = key
    override fun make(): SecretKey = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey().also { key = it }
}

@RunWith(RobolectricTestRunner::class)
class SealedSessionTest {
    @get:Rule val folder = TemporaryFolder()

    private val keys = TestKeys()
    private val file get() = folder.root.resolve("session")
    private fun sessions() = SealedSession(SealedFile(file, keys))

    private val session = UserSession(
        accessToken = "access-secret",
        refreshToken = "refresh-secret",
        expiresIn = 3600,
        tokenType = "bearer",
        user = UserInfo(aud = "authenticated", id = "u1", email = "sam@example.com"),
    )

    private fun assertSignedOut(from: SealedSession) = runTest {
        assertNull(from.loadSessionOrNull())
        assertEquals(Stored.None, from.stored.value)
        assertFalse(file.exists())
    }

    @Test fun `nothing of the sign-in can be read in the file`() = runTest {
        sessions().saveSession(session)
        val onDisk = file.readBytes().toString(Charsets.ISO_8859_1)
        for (secret in listOf("refresh-secret", "access-secret", "sam@example.com", "u1")) assertFalse(secret, secret in onDisk)
    }

    @Test fun `it reads back the same after the app was closed`() = runTest {
        sessions().saveSession(session)
        val again = sessions()
        assertEquals(Stored.Unread, again.stored.value)
        assertEquals(session, again.loadSession())
        assertEquals(Stored.Session(session), again.stored.value)
    }

    @Test fun `saving twice never writes the same bytes`() = runTest {
        sessions().saveSession(session)
        val first = file.readBytes()
        sessions().saveSession(session)
        assertFalse(first.contentEquals(file.readBytes()))
    }

    @Test fun `on a phone with no room left you stay signed in until the app is closed`() = runTest {
        sessions().saveSession(session.copy(refreshToken = "used up"))
        file.resolveSibling("session.new").mkdir() // so nothing new can be written there
        val now = sessions()
        now.saveSession(session)
        assertEquals(Stored.Session(session), now.stored.value)
        // The older one no longer works, so it doesn't wait there to fail.
        assertSignedOut(sessions())
    }

    @Test fun `a file changed by one byte is signed out, and deleted`() = runTest {
        sessions().saveSession(session)
        file.writeBytes(file.readBytes().also { it[it.size / 2] = (it[it.size / 2] + 1).toByte() })
        assertSignedOut(sessions())
    }

    @Test fun `a file cut short is signed out, and deleted`() = runTest {
        file.writeBytes(byteArrayOf(1, 2, 3))
        keys.make()
        assertSignedOut(sessions())
    }

    @Test fun `a key the phone no longer has is signed out, and deleted`() = runTest {
        sessions().saveSession(session)
        keys.key = null
        assertSignedOut(sessions())
    }

    @Test fun `another key is signed out, and deleted`() = runTest {
        sessions().saveSession(session)
        keys.make()
        assertSignedOut(sessions())
    }

    @Test fun `no file means no session`() {
        val sessions = sessions()
        assertThrows(NoSessionFoundException::class.java) { runTest { sessions.loadSession() } }
        assertSignedOut(sessions)
    }

    @Test fun `deleting leaves nothing`() = runTest {
        val sessions = sessions()
        sessions.saveSession(session)
        sessions.deleteSession()
        assertSignedOut(sessions)
    }

    @Test fun `the word for the browser is kept sealed too`() = runTest {
        val file = folder.root.resolve("verifier")
        SealedVerifier(SealedFile(file, keys)).saveCodeVerifier("verifier-secret")
        assertTrue(file.exists())
        assertFalse("verifier-secret" in file.readBytes().toString(Charsets.ISO_8859_1))
        val again = SealedVerifier(SealedFile(file, keys))
        assertEquals("verifier-secret", again.loadCodeVerifier())
        again.deleteCodeVerifier()
        assertNull(again.loadCodeVerifier())
    }
}
