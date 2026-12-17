package com.chatflex.chatflex_customer

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * «شارك الشاشة» on Android, the same contract as the iPhone (screen_share.dart):
 * Android's own "start recording or casting" dialog, then about one small
 * picture of the screen a second goes to the voice chat, also while the person
 * is in another app. Nothing is recorded or kept: each picture replaces the last.
 */
class ScreenShare(private val activity: Activity) : EventChannel.StreamHandler {
  companion object {
    const val REQUEST = 7341
    private var instance: ScreenShare? = null

    @Volatile var sharing = false
      private set

    internal fun setSharing(on: Boolean) {
      sharing = on
      instance?.emit(mapOf("type" to "state", "sharing" to on))
    }

    internal fun frame(jpeg: ByteArray, changed: Boolean) {
      instance?.emit(mapOf("type" to "frame", "jpeg" to jpeg, "changed" to changed))
    }
  }

  private val main = Handler(Looper.getMainLooper())
  private var sink: EventChannel.EventSink? = null

  fun attach(messenger: BinaryMessenger) {
    instance = this
    EventChannel(messenger, "chatflex/screen_share/events").setStreamHandler(this)
    MethodChannel(messenger, "chatflex/screen_share").setMethodCallHandler { call, result ->
      when (call.method) {
        "pick" -> {
          if (sharing) stopSharing() else ask()
          result.success(null)
        }
        "stop" -> {
          stopSharing()
          result.success(null)
        }
        "sharing" -> result.success(sharing)
        else -> result.notImplemented()
      }
    }
  }

  override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
    sink = events
  }

  override fun onCancel(arguments: Any?) {
    sink = null
  }

  private fun ask() {
    val manager = activity.getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
    activity.startActivityForResult(manager.createScreenCaptureIntent(), REQUEST)
  }

  /** The answer to Android's dialog: start sharing, or nothing if refused. */
  fun onResult(resultCode: Int, data: Intent?) {
    if (resultCode != Activity.RESULT_OK || data == null) {
      setSharing(false)
      return
    }
    val intent = Intent(activity, ScreenShareService::class.java)
      .putExtra(ScreenShareService.EXTRA_CODE, resultCode)
      .putExtra(ScreenShareService.EXTRA_DATA, data)
    if (Build.VERSION.SDK_INT >= 26) activity.startForegroundService(intent)
    else activity.startService(intent)
  }

  private fun stopSharing() {
    activity.stopService(Intent(activity, ScreenShareService::class.java))
    setSharing(false)
  }

  fun detach() {
    if (instance === this) instance = null
  }

  private fun emit(event: Map<String, Any?>) {
    main.post { sink?.success(event) }
  }
}

/**
 * Keeps the screen share (and the call's mic) going while the person is in
 * other apps, as Android requires, with an ongoing notice that says so.
 */
class ScreenShareService : Service() {
  companion object {
    const val EXTRA_CODE = "code"
    const val EXTRA_DATA = "data"
    private const val CHANNEL = "chatflex_screen_share"
    private const val NOTICE = 7342
    private const val MAX_SIDE = 512
    private const val EVERY_MS = 1000L
  }

  private var projection: MediaProjection? = null
  private var display: VirtualDisplay? = null
  private var reader: ImageReader? = null
  private var thread: HandlerThread? = null
  private var last = 0L
  private var lastWritten = 0L
  private var lastPrint: IntArray? = null

  override fun onBind(intent: Intent?): IBinder? = null

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    val code = intent?.getIntExtra(EXTRA_CODE, 0) ?: 0
    val data: Intent? = if (Build.VERSION.SDK_INT >= 33) {
      intent?.getParcelableExtra(EXTRA_DATA, Intent::class.java)
    } else {
      @Suppress("DEPRECATION")
      intent?.getParcelableExtra(EXTRA_DATA)
    }
    if (data == null || projection != null) {
      if (projection == null) stopSelf()
      return START_NOT_STICKY
    }
    goForeground()
    val manager = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
    val projection = try {
      manager.getMediaProjection(code, data)
    } catch (_: Throwable) {
      null
    }
    if (projection == null) {
      stopSelf()
      return START_NOT_STICKY
    }
    this.projection = projection
    capture(projection)
    ScreenShare.setSharing(true)
    return START_NOT_STICKY
  }

  private fun goForeground() {
    val notices = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    if (Build.VERSION.SDK_INT >= 26) {
      notices.createNotificationChannel(
        NotificationChannel(CHANNEL, "مشاركة الشاشة", NotificationManager.IMPORTANCE_LOW))
    }
    val open = PendingIntent.getActivity(
      this, 0,
      Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
      PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL)
    else @Suppress("DEPRECATION") Notification.Builder(this)
    val notice = builder
      .setSmallIcon(R.mipmap.ic_launcher)
      .setContentTitle("الأخطبوط يشوف شاشتك")
      .setContentText("ارجع لـ ChatFlex باش توقّف المشاركة.")
      .setContentIntent(open)
      .setOngoing(true)
      .build()
    if (Build.VERSION.SDK_INT >= 29) {
      // The microphone too, so the call keeps hearing the person in other apps.
      try {
        startForeground(
          NOTICE, notice,
          ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION or
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
      } catch (_: Throwable) {
        startForeground(NOTICE, notice, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
      }
    } else {
      startForeground(NOTICE, notice)
    }
  }

  private fun capture(projection: MediaProjection) {
    val metrics = resources.displayMetrics
    val scale = MAX_SIDE.toFloat() / max(metrics.widthPixels, metrics.heightPixels)
    val width = (metrics.widthPixels * minOf(1f, scale)).roundToInt().coerceAtLeast(2)
    val height = (metrics.heightPixels * minOf(1f, scale)).roundToInt().coerceAtLeast(2)
    val thread = HandlerThread("chatflex-screen").apply { start() }
    this.thread = thread
    val handler = Handler(thread.looper)
    // Android 14 asks for this before the screen is captured; the person can
    // also stop sharing from the status bar, which ends it here too.
    projection.registerCallback(object : MediaProjection.Callback() {
      override fun onStop() {
        stopSelf()
      }
    }, handler)
    val reader = ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 2)
    this.reader = reader
    reader.setOnImageAvailableListener({ onImage(it, width, height) }, handler)
    display = projection.createVirtualDisplay(
      "chatflex-screen", width, height, metrics.densityDpi,
      DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, reader.surface, null, handler)
  }

  private fun onImage(reader: ImageReader, width: Int, height: Int) {
    val image = try {
      reader.acquireLatestImage()
    } catch (_: Throwable) {
      null
    } ?: return
    image.use {
      val now = System.currentTimeMillis()
      if (now - last < EVERY_MS) return
      last = now
      val plane = it.planes[0]
      val padding = plane.rowStride - plane.pixelStride * width
      val padded = Bitmap.createBitmap(
        width + padding / plane.pixelStride, height, Bitmap.Config.ARGB_8888)
      padded.copyPixelsFromBuffer(plane.buffer)
      val bitmap =
        if (padded.width == width) padded
        else Bitmap.createBitmap(padded, 0, 0, width, height).also { padded.recycle() }
      val print = fingerprint(bitmap)
      val changed = lastPrint?.let { old -> difference(old, print) >= 10 } ?: true
      // An unchanged screen is sent now and then only, so the call can still
      // look at it while the person talks.
      if (!changed && now - lastWritten < 2000) {
        bitmap.recycle()
        return
      }
      val out = ByteArrayOutputStream()
      bitmap.compress(Bitmap.CompressFormat.JPEG, 60, out)
      bitmap.recycle()
      if (changed) lastPrint = print
      lastWritten = now
      ScreenShare.frame(out.toByteArray(), changed)
    }
  }

  /** A 16×16 grey thumbnail. */
  private fun fingerprint(bitmap: Bitmap): IntArray {
    val small = Bitmap.createScaledBitmap(bitmap, 16, 16, true)
    val pixels = IntArray(256)
    small.getPixels(pixels, 0, 16, 0, 0, 16, 16)
    if (small !== bitmap) small.recycle()
    return IntArray(256) { i ->
      val p = pixels[i]
      (((p shr 16) and 0xff) * 3 + ((p shr 8) and 0xff) * 6 + (p and 0xff)) / 10
    }
  }

  private fun difference(a: IntArray, b: IntArray): Double {
    if (a.size != b.size || a.isEmpty()) return 255.0
    var sum = 0
    for (i in a.indices) sum += abs(a[i] - b[i])
    return sum.toDouble() / a.size
  }

  override fun onDestroy() {
    display?.release()
    reader?.close()
    try {
      projection?.stop()
    } catch (_: Throwable) {}
    thread?.quitSafely()
    display = null
    reader = null
    projection = null
    ScreenShare.setSharing(false)
    if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE)
    else @Suppress("DEPRECATION") stopForeground(true)
    super.onDestroy()
  }
}
