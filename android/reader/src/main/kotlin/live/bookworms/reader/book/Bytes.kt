package live.bookworms.reader.book

import java.io.Closeable
import java.io.EOFException
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile

/** Where a book's bytes are: a file here, or somewhere they come from a stretch at a time. Any thread may ask, and waits. */
interface ByteSource {
    val size: Long

    /** These bytes, all of them. Throws an [IOException] when they can't be had. */
    fun read(from: Long, count: Int): ByteArray
}

class FileBytes(file: File) : ByteSource, Closeable {
    private val file = RandomAccessFile(file, "r")
    override val size: Long = this.file.length()

    override fun read(from: Long, count: Int): ByteArray = synchronized(file) {
        ByteArray(count).also { file.seek(from); file.readFully(it) }
    }

    override fun close() = file.close()
}

class MemoryBytes(private val data: ByteArray) : ByteSource {
    override val size get() = data.size.toLong()
    override fun read(from: Long, count: Int): ByteArray {
        if (from < 0 || count < 0 || from + count > data.size) throw EOFException()
        return data.copyOfRange(from.toInt(), from.toInt() + count)
    }
}
