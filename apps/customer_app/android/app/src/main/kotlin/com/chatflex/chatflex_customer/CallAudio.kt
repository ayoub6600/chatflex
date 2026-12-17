package com.chatflex.chatflex_customer

import android.annotation.SuppressLint
import android.content.Context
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
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit

/**
 * The live call's audio on Android, the same contract as iOS `CallAudio`
 * (call_audio.dart): the mic as 16 kHz PCM16 with the phone's echo canceller,
 * and the octopus's 24 kHz PCM16 voice on the loudspeaker, so the person can
 * cut in while it talks, like a phone call.
 */
class CallAudio(private val context: Context) : EventChannel.StreamHandler {
  companion object {
    private const val MIC_RATE = 16000
    private const val PLAY_RATE = 24000

    /** 40 ms of mic audio per frame sent up (close to iOS's tap size). */
    private const val MIC_CHUNK_BYTES = MIC_RATE / 25 * 2
  }

  private val main = Handler(Looper.getMainLooper())
  private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
  private var sink: EventChannel.EventSink? = null

  private var record: AudioRecord? = null
  private var track: AudioTrack? = null
  private val effects = mutableListOf<android.media.audiofx.AudioEffect>()
  private var micThread: Thread? = null
  private var playThread: Thread? = null
  private val queue = LinkedBlockingQueue<ByteArray>()
  @Volatile private var running = false
  @Volatile private var generation = 0
  private var speaker = true
  private var focus: AudioFocusRequest? = null
  private var oldMode = AudioManager.MODE_NORMAL

  fun attach(messenger: BinaryMessenger) {
    EventChannel(messenger, "chatflex/call_audio/events").setStreamHandler(this)
    MethodChannel(messenger, "chatflex/call_audio").setMethodCallHandler(::handle)
  }

  override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
    sink = events
  }

  override fun onCancel(arguments: Any?) {
    sink = null
  }

  private fun handle(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "start" -> try {
        start(call.argument<Boolean>("speaker") ?: true)
        result.success(null)
      } catch (error: Throwable) {
        stop()
        result.error("audio_start", error.toString(), null)
      }
      "play" -> {
        call.argument<ByteArray>("bytes")?.let { if (running) queue.offer(it) }
        result.success(null)
      }
      "flush" -> {
        flush()
        result.success(null)
      }
      "setSpeaker" -> {
        speaker = call.argument<Boolean>("on") ?: true
        applyRoute()
        emitRoute()
        result.success(null)
      }
      "stop" -> {
        stop()
        result.success(null)
      }
      else -> result.notImplemented()
    }
  }

  @SuppressLint("MissingPermission")
  private fun start(speaker: Boolean) {
    stop()
    this.speaker = speaker
    oldMode = audio.mode
    // Communication mode turns on the phone's call audio path: echo
    // cancellation that knows what the loudspeaker is playing.
    audio.mode = AudioManager.MODE_IN_COMMUNICATION
    requestFocus()
    applyRoute()

    val minRecord = AudioRecord.getMinBufferSize(
      MIC_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
    val record = AudioRecord(
      MediaRecorder.AudioSource.VOICE_COMMUNICATION, MIC_RATE,
      AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
      maxOf(minRecord, MIC_CHUNK_BYTES * 4))
    if (record.state != AudioRecord.STATE_INITIALIZED) {
      record.release()
      throw IllegalStateException("No usable microphone")
    }
    val session = record.audioSessionId
    if (AcousticEchoCanceler.isAvailable()) {
      AcousticEchoCanceler.create(session)?.let { it.enabled = true; effects.add(it) }
    }
    if (NoiseSuppressor.isAvailable()) {
      NoiseSuppressor.create(session)?.let { it.enabled = true; effects.add(it) }
    }
    if (AutomaticGainControl.isAvailable()) {
      AutomaticGainControl.create(session)?.let { it.enabled = true; effects.add(it) }
    }

    val minPlay = AudioTrack.getMinBufferSize(
      PLAY_RATE, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
    val track = AudioTrack.Builder()
      .setAudioAttributes(
        AudioAttributes.Builder()
          .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
          .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
          .build())
      .setAudioFormat(
        AudioFormat.Builder()
          .setSampleRate(PLAY_RATE)
          .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
          .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
          .build())
      .setTransferMode(AudioTrack.MODE_STREAM)
      .setBufferSizeInBytes(maxOf(minPlay, PLAY_RATE / 5 * 2))
      // The same session as the mic: the echo canceller hears what is played.
      .setSessionId(session)
      .build()

    this.record = record
    this.track = track
    running = true
    val run = ++generation
    record.startRecording()
    track.play()

    micThread = Thread({
      val buffer = ByteArray(MIC_CHUNK_BYTES)
      while (running && generation == run) {
        var read = 0
        while (read < buffer.size && running && generation == run) {
          val n = record.read(buffer, read, buffer.size - read)
          if (n <= 0) break
          read += n
        }
        if (read == buffer.size) {
          val chunk = buffer.copyOf()
          main.post { sink?.success(chunk) }
        } else if (running && generation == run) {
          emit(mapOf("type" to "error", "message" to "mic read failed"))
          Thread.sleep(40)
        }
      }
    }, "chatflex-call-mic").apply { start() }

    playThread = Thread({
      while (running && generation == run) {
        val pcm = try {
          queue.poll(100, TimeUnit.MILLISECONDS)
        } catch (_: InterruptedException) {
          null
        } ?: continue
        try {
          track.write(pcm, 0, pcm.size)
        } catch (error: Throwable) {
          emit(mapOf("type" to "error", "message" to error.toString()))
        }
      }
    }, "chatflex-call-play").apply { start() }

    emitRoute()
  }

  /** The person cut in: drop what the octopus was still going to say. */
  private fun flush() {
    queue.clear()
    track?.let {
      try {
        it.pause()
        it.flush()
        it.play()
      } catch (_: Throwable) {}
    }
  }

  private fun stop() {
    running = false
    generation++
    queue.clear()
    micThread?.interrupt()
    playThread?.interrupt()
    micThread = null
    playThread = null
    effects.forEach { try { it.release() } catch (_: Throwable) {} }
    effects.clear()
    record?.let {
      try { it.stop() } catch (_: Throwable) {}
      it.release()
    }
    track?.let {
      try { it.stop() } catch (_: Throwable) {}
      it.release()
    }
    record = null
    track = null
    abandonFocus()
    if (audio.mode == AudioManager.MODE_IN_COMMUNICATION) {
      if (Build.VERSION.SDK_INT >= 31) audio.clearCommunicationDevice()
      @Suppress("DEPRECATION")
      audio.isSpeakerphoneOn = false
      audio.mode = oldMode
    }
  }

  /** Loudspeaker unless the person picked the earpiece; a headset wins. */
  private fun applyRoute() {
    if (Build.VERSION.SDK_INT >= 31) {
      val devices = audio.availableCommunicationDevices
      val headset = devices.firstOrNull {
        it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
          it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
          it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
          it.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
          it.type == AudioDeviceInfo.TYPE_USB_HEADSET
      }
      val wanted = headset ?: devices.firstOrNull {
        it.type == if (speaker) AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
        else AudioDeviceInfo.TYPE_BUILTIN_EARPIECE
      }
      if (wanted != null) audio.setCommunicationDevice(wanted)
    } else {
      @Suppress("DEPRECATION")
      audio.isSpeakerphoneOn = speaker && !audio.isWiredHeadsetOn
    }
  }

  private fun emitRoute() {
    val loud = if (Build.VERSION.SDK_INT >= 31) {
      audio.communicationDevice?.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
    } else {
      @Suppress("DEPRECATION")
      audio.isSpeakerphoneOn
    }
    emit(mapOf("type" to "route", "speaker" to loud))
  }

  /** A phone call or another app taking the audio pauses the octopus. */
  private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
    when (change) {
      AudioManager.AUDIOFOCUS_LOSS, AudioManager.AUDIOFOCUS_LOSS_TRANSIENT ->
        emit(mapOf("type" to "interrupted"))
      AudioManager.AUDIOFOCUS_GAIN -> {
        if (running) {
          audio.mode = AudioManager.MODE_IN_COMMUNICATION
          applyRoute()
          emit(mapOf("type" to "resumed"))
          emitRoute()
        }
      }
    }
  }

  private fun requestFocus() {
    if (Build.VERSION.SDK_INT >= 26) {
      val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
        .setAudioAttributes(
          AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build())
        .setOnAudioFocusChangeListener(focusListener, main)
        .build()
      focus = request
      audio.requestAudioFocus(request)
    } else {
      @Suppress("DEPRECATION")
      audio.requestAudioFocus(
        focusListener, AudioManager.STREAM_VOICE_CALL, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
    }
  }

  private fun abandonFocus() {
    if (Build.VERSION.SDK_INT >= 26) {
      focus?.let { audio.abandonAudioFocusRequest(it) }
      focus = null
    } else {
      @Suppress("DEPRECATION")
      audio.abandonAudioFocus(focusListener)
    }
  }

  private fun emit(event: Map<String, Any?>) {
    main.post { sink?.success(event) }
  }
}
