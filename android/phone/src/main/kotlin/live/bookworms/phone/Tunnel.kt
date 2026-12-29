package live.bookworms.phone

import java.io.Closeable
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.Executors

/**
 * Leads from 127.0.0.1 on the phone to the computer it is simulated on. The database only takes
 * pictures from the local Supabase's own address (is_uploaded_avatar), so the app has to use that
 * one. Unlike adb's own tunnel it goes over the phone's network, so airplane mode cuts it.
 */
class Tunnel(port: Int) : Closeable {
    private val door = ServerSocket(port, 50, InetAddress.getByName("127.0.0.1"))
    private val threads = Executors.newCachedThreadPool()

    init {
        threads.execute {
            while (!door.isClosed) {
                val inside = try {
                    door.accept()
                } catch (_: IOException) {
                    break
                }
                threads.execute { lead(inside, port) }
            }
        }
    }

    private fun lead(inside: Socket, port: Int) {
        try {
            val outside = Socket(COMPUTER, port)
            threads.execute { pass(inside.getInputStream(), outside.getOutputStream(), inside, outside) }
            pass(outside.getInputStream(), inside.getOutputStream(), inside, outside)
        } catch (_: IOException) {
            inside.close()
        }
    }

    private fun pass(from: InputStream, to: OutputStream, vararg ends: Socket) {
        try {
            from.copyTo(to)
        } catch (_: IOException) {
            // One side hung up.
        } finally {
            ends.forEach(Socket::close)
        }
    }

    override fun close() {
        door.close()
        threads.shutdownNow()
    }

    companion object {
        /** How a simulated phone reaches the computer it runs on. */
        const val COMPUTER = "10.0.2.2"
    }
}
