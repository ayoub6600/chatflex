package com.chatflex.chatflex_customer

import android.content.Intent
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterFragmentActivity() {
  private var callAudio: CallAudio? = null
  private var screenShare: ScreenShare? = null

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    val messenger = flutterEngine.dartExecutor.binaryMessenger
    // The octopus's live voice chat: echo-cancelled call audio and «شارك الشاشة».
    callAudio = CallAudio(applicationContext).also { it.attach(messenger) }
    screenShare = ScreenShare(this).also { it.attach(messenger) }
    ImagePaste(applicationContext).attach(messenger)
  }

  @Deprecated("Deprecated in Java")
  override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
    if (requestCode == ScreenShare.REQUEST) {
      screenShare?.onResult(resultCode, data)
      return
    }
    @Suppress("DEPRECATION")
    super.onActivityResult(requestCode, resultCode, data)
  }

  override fun onDestroy() {
    screenShare?.detach()
    super.onDestroy()
  }
}
