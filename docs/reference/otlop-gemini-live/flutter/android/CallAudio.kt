package com.otlop.customer

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.AutomaticGainControl
import android.media.audiofx.NoiseSuppressor
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

/**
 * «فريق دعم أطلب» live call audio (see lib/app/support_assistant/call_audio.dart).
 *
 * Mic: AudioRecord VOICE_COMMUNICATION at 16 kHz mono PCM16 with the platform echo canceller, noise suppressor and
 * gain control, streamed to Dart in 40 ms frames. Agent: AudioTrack USAGE_VOICE_COMMUNICATION at 24 kHz mono PCM16 on
 * the same audio session, in MODE_IN_COMMUNICATION, so the echo canceller removes the agent's voice from the mic and the
 * customer can interrupt by speaking. A microphone foreground service (CallService) keeps the call running with an
 * ongoing notification while the app is in the background.
 *
 * Recording (Team calls v2: every call, `startRecording(path)`): a [CallRecorder] writes the echo-cancelled mic + the
 * voice really written to the track into one .m4a (never the speaker picked up again, so no echo comes back);
 * `stopRecording` closes one file while the call goes on (a transfer), `stop` returns the last one's path.
 *
 * Echo (round 4, owner 2026-11-29: the agent heard its own «أهلا» and stopped; ported from Goal Master): the call
 * starts on the EARPIECE with a PROXIMITY_SCREEN_OFF_WAKE_LOCK (screen dark at the ear), the loudspeaker one tap away;
 * the echo canceller is switched on again after every route change, and the real route is reported to Dart
 * ({type: route, speaker, earpiece}) for the adaptive echo gate (lib/app/support_assistant/call_quality.dart).
 */
object CallAudio : EventChannel.StreamHandler {
    private const val MIC_RATE = 16000
    private const val PLAY_RATE = 24000
    private const val FRAME_BYTES = 1280 // 40 ms at 16 kHz mono PCM16

    private lateinit var appContext: Context
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null

    private var record: AudioRecord? = null
    private var track: AudioTrack? = null
    private var aec: AcousticEchoCanceler? = null
    private var ns: NoiseSuppressor? = null
    private var agc: AutomaticGainControl? = null
    private var captureThread: Thread? = null
    private var playThread: Thread? = null
    private val queue = LinkedBlockingQueue<Pair<Int, ShortArray>>()
    @Volatile private var recorder: CallRecorder? = null
    // Restaurant room tone, mixed in software into the SAME AudioTrack as the voice (so the echo canceller hears it).
    @Volatile private var ambience: ShortArray? = null
    @Volatile private var ambienceGain = 0f
    // The ringback loop (one ring + its pause), mixed into the same track: it keeps going whatever the route does, so
    // the first ring is never lost (build 36: «الرنين في البداية ما اشتغلش»). ringStart = restart it from the top.
    @Volatile private var ring: ShortArray? = null
    @Volatile private var ringStart = false
    private var focusRequest: AudioFocusRequest? = null
    private val epoch = AtomicInteger(0)
    @Volatile private var running = false
    private var speaker = false
    private var proximity: PowerManager.WakeLock? = null
    private var deviceListener: Any? = null // AudioManager.OnCommunicationDeviceChangedListener (Android 12+)
    private var previousMode = AudioManager.MODE_NORMAL

    fun register(messenger: BinaryMessenger, context: Context) {
        appContext = context.applicationContext
        EventChannel(messenger, "otlop/call_audio/events").setStreamHandler(this)
        MethodChannel(messenger, "otlop/call_audio").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> {
                        start(
                            call.argument<Boolean>("speaker") ?: false,
                            call.argument<String>("title") ?: "",
                            call.argument<String>("text") ?: "",
                        )
                        result.success(null)
                    }
                    "play" -> {
                        call.argument<ByteArray>("bytes")?.let { if (running) queue.offer(Pair(epoch.get(), toShorts(it))) }
                        result.success(null)
                    }
                    "setAmbience" -> {
                        ambienceGain = (call.argument<Double>("gain") ?: 0.04).toFloat().coerceIn(0f, 1f)
                        ambience = call.argument<ByteArray>("bytes")?.let { toShorts(it) }?.takeIf { it.isNotEmpty() }
                        result.success(null)
                    }
                    "stopAmbience" -> {
                        ambience = null
                        result.success(null)
                    }
                    "startRing" -> {
                        ring = call.argument<ByteArray>("bytes")?.let { toShorts(it) }?.takeIf { it.isNotEmpty() }
                        ringStart = true
                        result.success(null)
                    }
                    "stopRing" -> {
                        ring = null
                        result.success(null)
                    }
                    "flush" -> {
                        flush()
                        result.success(null)
                    }
                    "setSpeaker" -> {
                        speaker = call.argument<Boolean>("on") ?: false
                        applyRoute(force = true)
                        result.success(null)
                    }
                    "startRecording" -> {
                        val path = call.argument<String>("path")
                        // A recording problem never stops the call: no recorder, the call goes on.
                        val ok = running && !path.isNullOrEmpty() && recorder == null &&
                            CallRecorder(path).let { r -> r.start().also { if (it) recorder = r } }
                        result.success(ok)
                    }
                    "setMuted" -> {
                        recorder?.muted = call.argument<Boolean>("on") ?: false
                        result.success(null)
                    }
                    "stopRecording" -> {
                        // One file ends (a transfer: the next agent's part starts its own), the call goes on.
                        val rcd = recorder
                        recorder = null
                        if (rcd == null) {
                            result.success(null)
                        } else {
                            thread(name = "otlop-call-rec-stop") {
                                val path = try { rcd.stop() } catch (_: Exception) { null }
                                main.post { result.success(path) }
                            }
                        }
                    }
                    "stop" -> {
                        // Finalising a recording waits for the encoder: off the main thread.
                        thread(name = "otlop-call-stop") {
                            val path = try { stop() } catch (_: Exception) { null }
                            main.post { result.success(path) }
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                if (call.method == "start") stop()
                result.error("call_audio", e.message, null)
            }
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    private fun audioManager() = appContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    /** True while a call's audio runs: MainActivity then goes to the background instead of finishing (which would end
     *  the Flutter engine, and with it the call, while the mic and the notification kept going). */
    val isActive: Boolean get() = running

    @Synchronized
    private fun start(speakerOn: Boolean, title: String, text: String) {
        stop()
        if (appContext.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            throw IllegalStateException("microphone permission missing")
        }
        speaker = speakerOn
        val am = audioManager()
        previousMode = am.mode
        am.mode = AudioManager.MODE_IN_COMMUNICATION
        requestFocus(am)
        // Start the microphone foreground service while the app is in the foreground (required on Android 14+).
        try {
            CallService.start(appContext, title, text)
        } catch (_: Exception) {
            // The call still works in the foreground; it may stop in the background on this device.
        }

        val minIn = AudioRecord.getMinBufferSize(MIC_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        val rec = AudioRecord(
            MediaRecorder.AudioSource.VOICE_COMMUNICATION,
            MIC_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            maxOf(minIn, FRAME_BYTES * 4),
        )
        if (rec.state != AudioRecord.STATE_INITIALIZED) {
            rec.release()
            throw IllegalStateException("microphone unavailable")
        }
        record = rec
        val session = rec.audioSessionId
        if (AcousticEchoCanceler.isAvailable()) aec = AcousticEchoCanceler.create(session)?.apply { enabled = true }
        if (NoiseSuppressor.isAvailable()) ns = NoiseSuppressor.create(session)?.apply { enabled = true }
        if (AutomaticGainControl.isAvailable()) agc = AutomaticGainControl.create(session)?.apply { enabled = true }

        val minOut = AudioTrack.getMinBufferSize(PLAY_RATE, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
        val out = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setSampleRate(PLAY_RATE)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .build()
            )
            .setBufferSizeInBytes(maxOf(minOut, 9600))
            .setTransferMode(AudioTrack.MODE_STREAM)
            .setSessionId(session)
            .build()
        track = out
        out.play()
        running = true
        applyRoute(force = false)
        watchDevices(am)

        rec.startRecording()
        captureThread = thread(name = "otlop-call-mic") {
            val buf = ByteArray(FRAME_BYTES)
            while (running) {
                val n = rec.read(buf, 0, buf.size)
                if (n > 0) {
                    try { recorder?.mic(buf, n) } catch (_: Exception) {}
                    val frame = buf.copyOf(n)
                    main.post { sink?.success(frame) }
                } else if (n < 0) {
                    main.post { sink?.success(mapOf("type" to "error", "message" to "mic read $n")) }
                    break
                }
            }
        }
        playThread = thread(name = "otlop-call-play") {
            // A continuous 20 ms mixer: voice (from the queue) + the ambience loop, written in small blocking slices,
            // so an interruption (new epoch) cuts the voice within ~20 ms while the room tone keeps going.
            val frame = ShortArray(480)
            val voice = ShortArray(480) // the voice alone (no room tone), for the recording
            var cur: ShortArray? = null
            var curEpoch = 0
            var pos = 0
            var ambPos = 0
            var ringPos = 0
            while (running) {
                val amb = ambience
                val rng = ring
                if (cur == null && amb == null && rng == null) {
                    // Nothing to play: wait for voice without spinning.
                    val item = queue.poll(100, TimeUnit.MILLISECONDS) ?: continue
                    cur = item.second; curEpoch = item.first; pos = 0
                }
                val gain = ambienceGain
                if (ringStart) { ringStart = false; ringPos = 0 }
                var hadVoice = false
                for (i in frame.indices) {
                    var v = 0f
                    voice[i] = 0
                    if (cur != null && curEpoch != epoch.get()) cur = null
                    if (cur == null) {
                        val item = queue.poll()
                        if (item != null && item.first == epoch.get()) {
                            cur = item.second; curEpoch = item.first; pos = 0
                        }
                    }
                    val c = cur
                    if (c != null) {
                        voice[i] = c[pos]
                        v += c[pos++]
                        hadVoice = true
                        if (pos >= c.size) cur = null
                    }
                    if (amb != null) {
                        v += amb[ambPos % amb.size] * gain
                        ambPos = (ambPos + 1) % amb.size
                    }
                    if (rng != null) {
                        v += rng[ringPos % rng.size]
                        ringPos = (ringPos + 1) % rng.size
                    }
                    frame[i] = v.coerceIn(-32768f, 32767f).toInt().toShort()
                }
                if (out.write(frame, 0, frame.size) < 0) break
                // Blocking writes = real time, so the recorder gets the voice when it reached the speaker.
                val rcd = recorder
                if (rcd != null && hadVoice) try { rcd.played(voice) } catch (_: Exception) {}
            }
        }
    }

    private fun toShorts(bytes: ByteArray): ShortArray {
        val out = ShortArray(bytes.size / 2)
        java.nio.ByteBuffer.wrap(bytes).order(java.nio.ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(out)
        return out
    }

    private fun flush() {
        epoch.incrementAndGet()
        queue.clear()
        // The voice still waiting in the track buffer was never heard: it leaves the recording too.
        recorder?.dropPlayed()
        track?.let {
            try {
                it.pause()
                it.flush()
                it.play()
            } catch (_: Exception) {
            }
        }
    }

    private fun applyRoute(force: Boolean) {
        val am = audioManager()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val devices = am.availableCommunicationDevices
            val externalTypes = setOf(
                AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
                AudioDeviceInfo.TYPE_BLE_HEADSET,
                AudioDeviceInfo.TYPE_WIRED_HEADSET,
                AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
                AudioDeviceInfo.TYPE_USB_HEADSET,
            )
            val external = devices.firstOrNull { it.type in externalTypes }
            val target = if (speaker && (force || external == null)) {
                devices.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER }
            } else {
                external ?: devices.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE }
            }
            if (target != null) am.setCommunicationDevice(target)
            reportRoute(am, target)
        } else {
            @Suppress("DEPRECATION")
            am.isSpeakerphoneOn = speaker
            @Suppress("DEPRECATION")
            val wired = am.isWiredHeadsetOn || am.isBluetoothScoOn
            routed(speaker, !speaker && !wired)
        }
    }

    private fun reportRoute(am: AudioManager, target: AudioDeviceInfo? = null) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val type = (target ?: am.communicationDevice)?.type
        routed(type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER, type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE)
    }

    /** Headset in/out, Bluetooth: the echo gate and the proximity sensor follow the real output (Android 12+). */
    private fun watchDevices(am: AudioManager) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || deviceListener != null) return
        try {
            val l = AudioManager.OnCommunicationDeviceChangedListener { device ->
                if (running) {
                    ensureEchoCanceller()
                    routed(device?.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER, device?.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE)
                }
            }
            am.addOnCommunicationDeviceChangedListener(appContext.mainExecutor, l)
            deviceListener = l
        } catch (_: Exception) {
        }
    }

    private fun unwatchDevices(am: AudioManager) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val l = deviceListener as? AudioManager.OnCommunicationDeviceChangedListener ?: return
        try { am.removeOnCommunicationDeviceChangedListener(l) } catch (_: Exception) {}
        deviceListener = null
    }

    /** Some devices drop the platform effects on a route change: the echo canceller must stay on for the whole call. */
    private fun ensureEchoCanceller() {
        try { aec?.let { if (!it.enabled) it.enabled = true } } catch (_: Exception) {}
        try { ns?.let { if (!it.enabled) it.enabled = true } } catch (_: Exception) {}
    }

    /** The real route to Dart (the echo gate is stricter on the loudspeaker); the screen turns off at the ear only. */
    private fun routed(loudspeaker: Boolean, earpiece: Boolean) {
        ensureEchoCanceller()
        setProximity(earpiece && running)
        main.post { sink?.success(mapOf("type" to "route", "speaker" to loudspeaker, "earpiece" to earpiece)) }
    }

    private fun setProximity(on: Boolean) {
        try {
            if (on) {
                if (proximity == null) {
                    val pm = appContext.getSystemService(Context.POWER_SERVICE) as PowerManager
                    if (pm.isWakeLockLevelSupported(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK)) {
                        proximity = pm.newWakeLock(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK, "otlop:call-proximity")
                    }
                }
                proximity?.let { if (!it.isHeld) it.acquire(60 * 60 * 1000L) }
            } else {
                proximity?.let { if (it.isHeld) it.release(PowerManager.RELEASE_FLAG_WAIT_FOR_NO_PROXIMITY) }
            }
        } catch (_: Exception) {
        }
    }

    /** Asks the other apps to pause (music, videos) for the call, like a phone call does; abandoned in stop(). */
    private fun requestFocus(am: AudioManager) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build()
                    )
                    .setOnAudioFocusChangeListener { }
                    .build()
                focusRequest = req
                am.requestAudioFocus(req)
            } else {
                @Suppress("DEPRECATION")
                am.requestAudioFocus(null, AudioManager.STREAM_VOICE_CALL, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
            }
        } catch (_: Exception) {
        }
    }

    private fun abandonFocus(am: AudioManager) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                focusRequest?.let { am.abandonAudioFocusRequest(it) }
            } else {
                @Suppress("DEPRECATION")
                am.abandonAudioFocus(null)
            }
        } catch (_: Exception) {
        }
        focusRequest = null
    }

    /** Returns the finished recording's path, or null. */
    @Synchronized
    private fun stop(): String? {
        val wasRunning = running || record != null || track != null
        running = false
        setProximity(false)
        ambience = null
        ring = null
        epoch.incrementAndGet()
        queue.clear()
        try { captureThread?.join(300) } catch (_: Exception) {}
        try { playThread?.join(300) } catch (_: Exception) {}
        captureThread = null
        playThread = null
        record?.let {
            try { it.stop() } catch (_: Exception) {}
            it.release()
        }
        record = null
        aec?.release(); aec = null
        ns?.release(); ns = null
        agc?.release(); agc = null
        track?.let {
            try {
                it.pause()
                it.flush()
                it.stop()
            } catch (_: Exception) {
            }
            it.release()
        }
        track = null
        val rcd = recorder
        recorder = null
        val path = try { rcd?.stop() } catch (_: Exception) { null }
        if (wasRunning) {
            val am = audioManager()
            unwatchDevices(am)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                am.clearCommunicationDevice()
            } else {
                @Suppress("DEPRECATION")
                am.isSpeakerphoneOn = false
            }
            am.mode = if (previousMode == AudioManager.MODE_IN_COMMUNICATION) AudioManager.MODE_NORMAL else previousMode
            abandonFocus(am)
            try { CallService.stop(appContext) } catch (_: Exception) {}
        }
        return path
    }
}
