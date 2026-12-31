package live.bookworms.app.usage

import android.app.ActivityManager
import android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
import android.app.ApplicationExitInfo
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import live.bookworms.app.BuildConfig
import live.bookworms.rules.CrashReport
import live.bookworms.rules.Usage

/** What the usage stats and crash reports say about the phone: nothing that tells one from another of its kind. */
class PhoneFacts(private val context: Context) {
    val facts = Usage.Facts(BuildConfig.VERSION_NAME, BuildConfig.VERSION_CODE.toString(), model(Build.MANUFACTURER, Build.MODEL), Build.VERSION.RELEASE)
    val arch: String = Build.SUPPORTED_ABIS.firstOrNull().orEmpty()

    private val folds = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && context.packageManager.hasSystemFeature(PackageManager.FEATURE_SENSOR_HINGE_ANGLE)
    private val activities = context.getSystemService(ActivityManager::class.java)

    fun looks(theme: String?) = context.resources.configuration.run {
        // Nothing says that a phone is folded: then it's a phone like any other.
        val layout = if (smallestScreenWidthDp < 600) "phone" else if (folds) "unfolded" else "tablet"
        Usage.Now(layout, Usage.theme(theme), Usage.textSize(fontScale))
    }

    /** Leaves [words] with Android, for when it says how the app ended. */
    fun note(words: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) runCatching { activities.setProcessStateSummary(words.encodeToByteArray().copyOf(minOf(words.length, 128))) }
    }

    /** How the app ended the last few times, when no code of ours saw it. Android 10 doesn't remember. */
    fun ends(): List<Ended> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return emptyList()
        return runCatching { activities.getHistoricalProcessExitReasons(null, 0, 5) }.getOrDefault(emptyList()).mapNotNull { end ->
            val how = when (end.reason) {
                ApplicationExitInfo.REASON_CRASH_NATIVE -> CrashReport.End.Native
                ApplicationExitInfo.REASON_ANR -> CrashReport.End.NoAnswer
                // Behind another app that's how Android makes room, and nothing broke.
                ApplicationExitInfo.REASON_LOW_MEMORY -> if (end.importance <= IMPORTANCE_FOREGROUND) CrashReport.End.Memory else return@mapNotNull null
                else -> return@mapNotNull null
            }
            Ended(end.timestamp, how, end.status, end.processStateSummary?.decodeToString().orEmpty())
        }
    }

    companion object {
        /** "Google Pixel 9". Some makers put their name in the model already. */
        fun model(maker: String, model: String) = if (model.startsWith(maker, ignoreCase = true)) model else "$maker $model"
    }
}
