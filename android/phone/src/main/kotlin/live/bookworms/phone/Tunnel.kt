package live.bookworms.phone

import java.io.Closeable
import java.io.IOException
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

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
                start(inside) { lead(inside, port) }
            }
        }
    }

    private fun lead(inside: Socket, port: Int) {
        val outside = try {
            Socket(COMPUTER, port)
        } catch (_: IOException) {
            return inside.close()
        }
        start(inside, outside) { pass(inside, outside) }
        pass(outside, inside)
    }

    private fun pass(from: Socket, to: Socket) {
        try {
            from.getInputStream().copyTo(to.getOutputStream())
        } catch (_: IOException) {
            // One side hung up.
        } finally {
            from.close()
            to.close()
        }
    }

    /** Does [work] on a thread of its own. The app can still call while a test ends: then it hangs up on it. */
    private fun start(vararg ends: Socket, work: () -> Unit) = try {
        threads.execute(work)
    } catch (_: RejectedExecutionException) {
        ends.forEach(Socket::close)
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
