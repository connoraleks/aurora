package live.bookworms.app.design

import android.graphics.Bitmap
import android.net.Uri
import androidx.activity.compose.LocalActivityResultRegistryOwner
import androidx.activity.result.ActivityResultRegistry
import androidx.activity.result.ActivityResultRegistryOwner
import androidx.activity.result.contract.ActivityResultContract
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.core.app.ActivityOptionsCompat
import kotlinx.coroutines.CompletableDeferred

/** The phone's own photo picker, and the photos in it. */
class PretendGallery {
    /** What's tapped there, or null to leave it. */
    var picked: Uri? = Uri.parse("content://photos/1")

    /** One in a cloud album takes a while. */
    var opening = CompletableDeferred(Unit)

    /** Null when it can't be opened. */
    var photo: PickedPhoto? = PickedPhoto(byteArrayOf(1, 2, 3), Bitmap.createBitmap(20, 30, Bitmap.Config.ARGB_8888))

    private val registry = object : ActivityResultRegistryOwner {
        override val activityResultRegistry = object : ActivityResultRegistry() {
            override fun <I, O> onLaunch(requestCode: Int, contract: ActivityResultContract<I, O>, input: I, options: ActivityOptionsCompat?) {
                dispatchResult(requestCode, picked)
            }
        }
    }

    @Composable
    fun Here(content: @Composable () -> Unit) = CompositionLocalProvider(LocalActivityResultRegistryOwner provides registry, LocalPhotos provides Photos { opening.await(); photo }, content = content)
}
