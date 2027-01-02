package live.bookworms.app.push

import java.io.IOException

/** Google's side of it, for tests. */
internal class PretendLine(override var reach: Reach = Reach.Yes) : PushLine {
    var number = "phone_one-0123456789"
    val asked = mutableListOf<String>()

    /** Runs before Google answers. Throw here to fail it, or wait here to hold it up. */
    var before: suspend (question: String) -> Unit = {}

    override suspend fun address(): String {
        asked += "address"
        before("address")
        return number
    }

    override suspend fun hangUp() {
        asked += "hangUp"
        before("hangUp")
    }

    fun offline() {
        before = { throw IOException("offline") }
    }
}

/** What Android says, as on 13 and up, where it has to be asked. */
internal class PretendSays(override var allows: Boolean = false, override val mustAsk: Boolean = true) : PhoneSays
