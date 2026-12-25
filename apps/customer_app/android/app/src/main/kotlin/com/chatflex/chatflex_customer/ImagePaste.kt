package com.chatflex.chatflex_customer

import android.content.ClipboardManager
import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/**
 * The copied picture for the message box's long-press menu. A picture pasted
 * from the keyboard's own clipboard goes to Flutter's text field without this.
 * Dart shrinks it.
 */
class ImagePaste(private val context: Context) {
  private val main = Handler(Looper.getMainLooper())
  private val clipboard =
    context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

  fun attach(messenger: BinaryMessenger) {
    MethodChannel(messenger, "chatflex/image_paste").setMethodCallHandler { call, result ->
      when (call.method) {
        "setActive" -> result.success(null)
        "hasImage" -> result.success(hasImage())
        "read" -> read(result)
        else -> result.notImplemented()
      }
    }
  }

  private fun hasImage(): Boolean =
    clipboard.primaryClipDescription?.hasMimeType("image/*") == true

  private fun imageUri(): Uri? {
    if (!hasImage()) return null
    val clip = clipboard.primaryClip ?: return null
    return (0 until clip.itemCount).firstNotNullOfOrNull { clip.getItemAt(it).uri }
  }

  private fun read(result: MethodChannel.Result) {
    val uri = runCatching { imageUri() }.getOrNull() ?: return result.success(null)
    thread {
      val bytes = runCatching {
        context.contentResolver.openInputStream(uri)?.use { input ->
          // Read one byte past the limit to tell a picture that is too large.
          val data = input.readNBytesCompat(MAX_BYTES + 1)
          if (data.size > MAX_BYTES) null else data
        }
      }.getOrNull()
      main.post { result.success(bytes) }
    }
  }

  private fun java.io.InputStream.readNBytesCompat(limit: Int): ByteArray {
    val out = java.io.ByteArrayOutputStream()
    val buffer = ByteArray(64 * 1024)
    while (out.size() < limit) {
      val count = read(buffer, 0, minOf(buffer.size, limit - out.size()))
      if (count < 0) break
      out.write(buffer, 0, count)
    }
    return out.toByteArray()
  }

  private companion object {
    const val MAX_BYTES = 30 * 1024 * 1024
  }
}
