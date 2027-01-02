package live.bookworms.app.data

import kotlinx.coroutines.flow.Flow
import live.bookworms.rules.ChatBook
import live.bookworms.rules.ChatFrom
import live.bookworms.rules.ChatPage
import live.bookworms.rules.Conversation
import live.bookworms.rules.ReportReason

/**
 * Messages: your clubs' chats and private ones with friends. The database decides who may read and
 * write what, and leaves out the words you haven't reached. By the rules of [BookBackend].
 */
interface ChatBackend {
    /** The latest first: [most] of them, of which something was last said [before] then. [words] are looked for in the names of clubs and friends. */
    suspend fun conversations(most: Int, before: String? = null, words: String? = null): List<Conversation>

    /** With the books a message in it can be about. Null when it isn't open to you, or isn't there. */
    suspend fun conversation(id: String): Conversation?

    /** A club's chat. Null when it's switched off, or you aren't in the club. */
    suspend fun clubChat(clubId: String): Conversation?

    /** The newest page, or the one before [from]. Refused when the chat isn't open to you. */
    suspend fun messages(id: String, from: ChatFrom? = null): ChatPage

    /** The chat with a friend, by its id, which this starts when there is none. Refused when you aren't friends. */
    suspend fun chatWith(friendId: String): String

    /** [clientId] is this phone's own id for it: sent again under the same one, it's still one message. The database adds how far you are in the book. */
    suspend fun sendMessage(id: String, clientId: String, words: String, replyTo: String?, bookId: String?)
    suspend fun editMessage(messageId: String, words: String)

    /** For everyone. */
    suspend fun deleteMessage(messageId: String)

    /** It's a spoiler for that book: whoever isn't as far gets the cover. */
    suspend fun coverMessage(messageId: String, bookId: String)
    suspend fun uncoverMessage(messageId: String)

    /** For you alone. */
    suspend fun revealMessage(messageId: String)
    suspend fun reactToMessage(messageId: String, kind: String, on: Boolean)

    /** Takes it down for the whole club, or puts it back. For the club's admins. */
    suspend fun hideMessage(messageId: String, hidden: Boolean)

    /** Everything in it is read. */
    suspend fun readConversation(id: String)
    suspend fun muteConversation(id: String, muted: Boolean)
    suspend fun reportMessage(messageId: String, reason: ReportReason, details: String?)

    /** Those of these books that you can open. */
    suspend fun chatBooks(ids: List<String>): List<ChatBook>

    /** A chat's id when there's something new in it, null when there might be in any. Says so for as long as somebody listens. */
    fun chatNews(): Flow<String?>
}
