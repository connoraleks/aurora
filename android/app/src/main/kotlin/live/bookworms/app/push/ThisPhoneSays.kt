package live.bookworms.app.push

import android.content.Context
import android.os.Build
import androidx.core.app.NotificationManagerCompat

class ThisPhoneSays(private val app: Context) : PhoneSays {
    override val allows get() = NotificationManagerCompat.from(app).areNotificationsEnabled()
    override val mustAsk get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
}
