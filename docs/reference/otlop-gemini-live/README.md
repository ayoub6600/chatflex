# Otlop «فريق أطلب» Gemini Live voice calls: reference copy for ChatFlex

These files are copied read-only from the owner's Otlop repos on their Mac, as a reference for ChatFlex's own Gemini Live call.
ChatFlex doesn't run this code. Nothing was changed in Otlop.

- Backend: `backend/`, from `unified-backend` at commit `8e64c86` (Laravel). The `*-excerpt.txt` files are `grep -n` excerpts, not whole files.
- App: `flutter/`, from `unified-customer` at commit `c5e2a7a`.
- `VOICE-CALLS-HOWTO.md`: Otlop's own write-up of the design (architecture, VAD, pitfalls, costs). Read it first.

Secrets: there are none. The Gemini key is env `GEMINI_ASSISTANT_KEY`, read in `config/support_assistant.php`. One Google Maps key in
`AppDelegate.swift` is replaced with `REDACTED_GOOGLE_MAPS_KEY`.

Where to look:
- Token minting: `GeminiClient::liveToken` / `liveTokenFor`, called from `AssistantConversation` (start) via `SupportAssistantController`.
- Locked setup (prompt, voice, tools, VAD, transcription): `AssistantPrompt::liveSetup()` and `inputConfig()`.
- Model, allowlist and `paid_key`: `AssistantSettings` (defaults `live_model = gemini-3.8-live`, `paid_key = false`, `allow_user_ids`).
- Client protocol: `flutter/lib/live_protocol.dart` (frames, parsing, echo gate, playback clock).
- The call itself: `assistant_call_controller.dart`.
- Native audio bridge: `call_audio.dart`.
- iOS VoiceProcessingIO engine: class `CallAudio` in `flutter/ios/AppDelegate.swift`.
- Android: `CallAudio.kt` + `CallService.kt`.

The AppDelegate also holds CallKit, ringing and maps code that has nothing to do with the call: take only `CallAudio` and its channel registration.
A smaller port of the same design is the FaceCar repo on the owner's Mac (`k2l-flutter`/`k2l-backend`, `Advisor*`). It isn't copied here.
