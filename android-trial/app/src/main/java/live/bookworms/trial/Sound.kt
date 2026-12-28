package live.bookworms.trial

import android.Manifest
import android.app.*
import android.content.*
import android.content.pm.*
import android.media.*
import android.media.projection.*
import android.os.*
import android.util.Log
import android.widget.*
import kotlin.math.*

/**
 * Can another app (Audible) be heard? Start it, play a book in Audible, come back and read the answer.
 * It listens to that app alone, keeps nothing, and reports only how loud the sound was.
 */
class SoundActivity : Activity() {
    private lateinit var says: TextView
    private var tone: AudioTrack? = null
    private val target get() = intent.getStringExtra("app") ?: AUDIBLE

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        says = TextView(this).apply { textSize = 18f; setPadding(48, 48, 48, 48) }
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; fitsSystemWindows = true; setPadding(48, 96, 48, 48) }
        col.addView(TextView(this).apply { textSize = 24f; text = "Can we hear Audible?" })
        fun button(t: String, act: () -> Unit) = col.addView(Button(this).apply { text = t; isAllCaps = false; setOnClickListener { act() } })
        button("1. Start listening") { start() }
        button("2. Open Audible and play a book for 20 seconds") { packageManager.getLaunchIntentForPackage(AUDIBLE)?.let { startActivity(it) } ?: Toast.makeText(this, "Audible isn't on this phone", Toast.LENGTH_LONG).show() }
        button("Test: a sound that allows it") { intent.putExtra("app", packageName); play(AudioAttributes.ALLOW_CAPTURE_BY_ALL) }
        button("Test: a sound that refuses it") { intent.putExtra("app", packageName); play(AudioAttributes.ALLOW_CAPTURE_BY_NONE) }
        button("Stop") { stopService(Intent(this, SoundService::class.java)); tone?.release(); tone = null }
        col.addView(says); setContentView(col); tick()
        intent.getStringExtra("auto")?.let { intent.putExtra("app", packageName); play(if (it == "none") AudioAttributes.ALLOW_CAPTURE_BY_NONE else AudioAttributes.ALLOW_CAPTURE_BY_ALL); start() }
    }
    override fun onDestroy() { super.onDestroy(); tone?.release() }

    private fun tick() { says.text = declared() + "\n\n" + SoundService.report; if (!isDestroyed) says.postDelayed({ tick() }, 500) }

    /** What the app's own settings file says. The app can still refuse while it plays, so only the sound itself settles it. */
    private fun declared(): String = try {
        val other = createPackageContext(target, 0); val x = other.assets.openXmlResourceParser("AndroidManifest.xml"); var v = "not set (allowed by default)"
        while (x.next() != 1) if (x.eventType == 2 && x.name == "application") for (i in 0 until x.attributeCount) if (x.getAttributeName(i) == "allowAudioPlaybackCapture") v = x.getAttributeValue(i)
        "$target ${packageManager.getPackageInfo(target, 0).versionName}: its settings file says allowAudioPlaybackCapture = $v"
    } catch (_: Exception) { "$target isn't on this phone" }

    private fun play(policy: Int) {
        tone?.release(); val rate = 44100
        val pcm = ShortArray(rate * 2) { (sin(2 * PI * 440 * it / rate) * 9000).toInt().toShort() }
        tone = AudioTrack.Builder().setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).setAllowedCapturePolicy(policy).build())
            .setAudioFormat(AudioFormat.Builder().setSampleRate(rate).setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
            .setTransferMode(AudioTrack.MODE_STATIC).setBufferSizeInBytes(pcm.size * 2).build().apply { write(pcm, 0, pcm.size); setLoopPoints(0, pcm.size, -1); play() }
        SoundService.reset(); Log.i("trial", "sound test: playing with policy $policy")
    }

    private fun start() {
        val need = arrayOf(Manifest.permission.RECORD_AUDIO) + if (Build.VERSION.SDK_INT >= 33) arrayOf(Manifest.permission.POST_NOTIFICATIONS) else emptyArray()
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) { requestPermissions(need, 1); return }
        startActivityForResult(getSystemService(MediaProjectionManager::class.java).createScreenCaptureIntent(), 2)
    }
    override fun onRequestPermissionsResult(c: Int, p: Array<out String>, r: IntArray) { if (r.firstOrNull() == PackageManager.PERMISSION_GRANTED) start() }
    override fun onActivityResult(c: Int, result: Int, data: Intent?) {
        if (c == 2 && result == RESULT_OK && data != null) startForegroundService(Intent(this, SoundService::class.java).putExtra("result", result).putExtra("data", data).putExtra("app", target))
    }
    companion object { const val AUDIBLE = "com.audible.application" }
}

class SoundService : Service() {
    @Volatile private var running = false
    private var projection: MediaProjection? = null
    override fun onBind(i: Intent?) = null
    override fun onStartCommand(i: Intent?, f: Int, id: Int): Int {
        if (i == null) return START_NOT_STICKY
        getSystemService(NotificationManager::class.java).createNotificationChannel(NotificationChannel("s", "Sound check", NotificationManager.IMPORTANCE_LOW))
        startForeground(1, Notification.Builder(this, "s").setContentTitle("Checking whether Audible can be heard").setSmallIcon(android.R.drawable.ic_btn_speak_now).build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        @Suppress("DEPRECATION") val data = i.getParcelableExtra<Intent>("data")!!; val app = i.getStringExtra("app")!!
        projection = getSystemService(MediaProjectionManager::class.java).getMediaProjection(i.getIntExtra("result", 0), data)!!.apply { registerCallback(object : MediaProjection.Callback() { override fun onStop() { running = false; stopSelf() } }, Handler(Looper.getMainLooper())) }
        Thread { listen(app) }.start(); return START_NOT_STICKY
    }
    @android.annotation.SuppressLint("MissingPermission")
    private fun listen(app: String) {
        running = true; reset()
        val uid = try { packageManager.getApplicationInfo(app, 0).uid } catch (_: Exception) { report = "$app isn't on this phone, so there is nothing to listen to"; stopSelf(); return }
        val config = AudioPlaybackCaptureConfiguration.Builder(projection!!).addMatchingUid(uid).build()
        val rate = 16000
        val rec = AudioRecord.Builder().setAudioPlaybackCaptureConfig(config).setAudioFormat(AudioFormat.Builder().setSampleRate(rate).setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_IN_MONO).build()).setBufferSizeInBytes(rate * 2).build()
        rec.startRecording(); val buf = ShortArray(rate / 10); var logged = 0L
        while (running) {
            val n = rec.read(buf, 0, buf.size); if (n <= 0) { SystemClock.sleep(50); continue }
            samples += n; for (k in 0 until n) { val v = abs(buf[k].toInt()); if (v > peak) peak = v; if (v > 100) loud++ }
            report = "Listening to $app only: ${samples / rate} s. Loudest: $peak of 32767. " + if (loud > rate / 2) "YES, WE CAN HEAR IT." else "Only silence so far."
            if (SystemClock.elapsedRealtime() - logged > 2000) { logged = SystemClock.elapsedRealtime(); Log.i("trial", "sound: $report") }
        }
        rec.stop(); rec.release()
    }
    override fun onDestroy() { running = false; projection?.stop() }
    companion object {
        @Volatile var report = "Not listening yet."; @Volatile private var peak = 0; @Volatile private var samples = 0L; @Volatile private var loud = 0
        fun reset() { peak = 0; samples = 0; loud = 0 }
    }
}
