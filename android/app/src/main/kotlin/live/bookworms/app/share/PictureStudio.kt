package live.bookworms.app.share

import android.graphics.Bitmap
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.io.File
import java.io.IOException
import java.time.ZoneId
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.PicturesBackend
import live.bookworms.app.data.SavedCopies
import live.bookworms.rules.Moment
import live.bookworms.rules.PictureLook
import live.bookworms.rules.PictureShape

/** A picture somebody asked for. */
data class Wanted(val moment: Moment, val shape: PictureShape, val look: PictureLook)

/**
 * The picture [wanted] last. While it's being drawn ([busy]) the one before stays to look at. When it
 * can't be, [wrong] says why, and asking [again] may help.
 */
data class Drawing(
    val wanted: Wanted? = null, val file: File? = null, val image: Bitmap? = null, val busy: Boolean = false, val wrong: String? = null, val again: Boolean = false, val saving: PhotoSave = PhotoSave.Not,
)

/** Whether this picture is among the phone's photos. */
enum class PhotoSave { Not, Saving, Saved, Failed }

/** The shape and look you picked last. */
data class PictureStyle(val shape: PictureShape = PictureShape.Square, val look: PictureLook = PictureLook.Night)

/** Has pictures of your reading drawn by the website, one at a time. It outlives the sheet that shows them, so turning the phone doesn't ask twice. */
class PictureStudio(private val backend: PicturesBackend, val files: PictureFiles, private val copies: SavedCopies, private val userId: String) : ViewModel() {
    private val picked = MutableStateFlow<PictureStyle?>(null)

    /** Kept on the phone for the next picture. Null until that's read. */
    val style: StateFlow<PictureStyle?> = picked.asStateFlow()

    private val now = MutableStateFlow(Drawing())
    val drawing: StateFlow<Drawing> = now.asStateFlow()
    private var work: Job? = null

    init {
        viewModelScope.launch {
            val last = copies.read(userId, COPY, keys)
            if (picked.value == null) picked.value = PictureStyle(PictureShape.of(last?.getOrNull(0)) ?: PictureShape.Square, PictureLook.of(last?.getOrNull(1)) ?: PictureLook.Night)
        }
    }

    fun pick(style: PictureStyle) {
        picked.value = style
        viewModelScope.launch { copies.write(userId, COPY, keys, listOf(style.shape.key, style.look.key)) }
    }

    /** The newest ask wins. One that's there or on its way isn't asked for again. */
    fun draw(wanted: Wanted) {
        if (wanted != now.value.wanted) start(wanted)
    }

    fun again() {
        now.value.wanted?.let(::start)
    }

    /** The sheet closed. Next time it's drawn anew, since you may have read on. */
    fun done() {
        work?.cancel()
        now.value = Drawing()
    }

    private fun start(wanted: Wanted) {
        work?.cancel()
        val before = now.value.takeIf { it.wanted?.moment?.plain == wanted.moment.plain }
        now.value = Drawing(wanted, before?.file, before?.image, busy = true)
        work = viewModelScope.launch {
            now.value = try {
                val file = files.keep(wanted.moment.fileName, backend.picture(wanted.moment, wanted.shape, wanted.look, ZoneId.systemDefault()))
                files.open(file)?.let { Drawing(wanted, file, it) } ?: Drawing(wanted, wrong = CANT, again = true)
            } catch (e: BackendError) {
                Drawing(wanted, wrong = e.forReader ?: if (e.isOffline) OFFLINE else CANT, again = e.forReader == null || (e.status ?: 0) >= 500)
            } catch (_: IOException) {
                // No room on the phone.
                Drawing(wanted, wrong = CANT, again = true)
            }
        }
    }

    /** Puts the picture among the phone's photos. */
    fun save() {
        val picture = now.value
        val file = picture.file ?: return
        if (picture.busy || picture.saving == PhotoSave.Saving || picture.saving == PhotoSave.Saved) return
        now.value = picture.copy(saving = PhotoSave.Saving)
        viewModelScope.launch {
            val saved = files.toPhotos(file)
            if (now.value.file == file && !now.value.busy) now.value = now.value.copy(saving = if (saved) PhotoSave.Saved else PhotoSave.Failed)
        }
    }

    private companion object {
        const val COPY = "picture-style"
        const val CANT = "The picture couldn't be drawn. Try again."
        const val OFFLINE = "The picture couldn't be drawn. Check your connection and try again."
        val keys = ListSerializer(String.serializer())
    }
}
