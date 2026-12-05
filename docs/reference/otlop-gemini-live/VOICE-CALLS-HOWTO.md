# «فريق أطلب» — AI voice calls: how it is built (for re-use in other projects)

Written 2026-11-28 for the Goal Master session. Everything here is live in Otlop production.
Read the code directly; paths are absolute. A smaller, cleaner port of the same design exists in FaceCar
(`/Users/ayoubbelhaj/Developer/otlop/k2l-flutter` + `/Users/ayoubbelhaj/Developer/otlop/k2l-backend`, `app/Services/Advisor/*`,
`lib/features/advisor/call/*`) — start there if you want the minimum.

## 0. Repos

| Part | Path (git worktree) | Branch |
|---|---|---|
| API (Laravel) | `/Users/ayoubbelhaj/Developer/otlop/worktrees/unified-backend` | `feature/support-team-assistant` |
| Admin (Laravel, web + `/m` mobile web) | `/Users/ayoubbelhaj/Developer/otlop/worktrees/unified-admin` | `feature/support-team-assistant` |
| Customer app (Flutter) | `/Users/ayoubbelhaj/Developer/otlop/worktrees/unified-customer` | `feature/support-team-assistant` |
| Store app (Flutter, receives team calls) | `/Users/ayoubbelhaj/Developer/otlop/worktrees/unified-store` | `feature/support-team-calls` |
| Browser prototype of the protocol | `/Users/ayoubbelhaj/Developer/otlop/voice-lab/site/index.html` | — |
| Specs / contracts | `/Users/ayoubbelhaj/Developer/otlop/voice-lab/SPEC-*.md` | — |

## 1. Architecture

```
Phone ──POST /api/assistant/sessions──▶ API ──POST /v1beta/auth_tokens (server key)──▶ Google
  ◀── {session_id, call:{token, ws_url, setup, max_seconds}, greeting} ──┘
Phone ══ WebSocket (wss, ?access_token=<ephemeral>) ══▶ Gemini Live   (audio both ways, DIRECT, no relay)
Phone ──POST /api/assistant/sessions/{id}/tool {name,args}──▶ API runs the tool ──▶ phone sends toolResponse to Google
Phone ──POST /api/assistant/sessions/{id}/end {seconds, usage, transcript}──▶ API (logs, memory, billing counters)
```

- **Model:** Gemini Live `gemini-3.8-live` (admin setting `live_model`). Text chat uses `generateContent` with function calling on
  the server (`gemini-flash-lite-latest`, fallbacks `gemini-3.5-flash`, `gemini-flash-latest`). Voice notes and generated
  prompts use TTS `gemini-3.1-flash-tts-preview` (PCM 24 kHz → WAV).
- **No server relay.** The phone talks to Google directly with a **single-use ephemeral token**; the Google key never leaves the
  server. Token request (`GeminiClient::liveToken`): `uses: 1`, `expireTime = now + max_call + 60 s`,
  `newSessionExpireTime = now + 60 s`, and `bidiGenerateContentSetup` = the WHOLE setup (system prompt, tools, voice, VAD).
  The setup is locked inside the token, so a modified app cannot change the prompt or the tools. Endpoint:
  `wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained?access_token=…`.
  The app must send exactly the `setup` it got back.
- **Audio:** mic PCM16 mono **16 kHz** → base64 → `{"realtimeInput":{"audio":{"data":…,"mimeType":"audio/pcm;rate=16000"}}}`;
  model audio arrives as PCM16 **24 kHz** in `serverContent.modelTurn.parts[].inlineData`. No codec, raw PCM.
- **Voice detection / barge-in:** Google's VAD in the setup:
  `realtimeInputConfig.automaticActivityDetection = {startOfSpeechSensitivity: START_SENSITIVITY_HIGH, endOfSpeechSensitivity: END_SENSITIVITY_LOW, silenceDurationMs: 800}`
  (1200 for blind customers) + `inputAudioTranscription {languageCodes:[ar,en]}` + `outputAudioTranscription {}`. On
  `serverContent.interrupted` the phone flushes its playback queue at once. If Google refuses the VAD fields (400) the server
  asks for a token once more without them (`GeminiClient::liveTokenFor`).
- **Latency tricks:** the token request and the WebSocket open run while the phone plays 2–3 ringback rings; the model is told to
  speak first (a hidden "system" text turn right after `setupComplete`); captions come from the transcriptions, not from a second
  model; tool calls are small JSON; the prompt is cached server-side per session.

## 2. Server (API)

Files (all under `unified-backend`):
- `config/support_assistant.php` — key from env `GEMINI_ASSISTANT_KEY`, `ws_url`, models, timeouts, retention.
- `app/Services/SupportAssistant/GeminiClient.php` — HTTP to Google (key only in the `x-goog-api-key` header, never logged),
  `liveToken`/`liveTokenFor`, `generateOnce`, `modelContent()` (see pitfalls), TTS.
- `AssistantConversation.php` — start (limits, resume a text chat < 60 min, token), message loop for text, end.
- `AssistantPrompt.php` — system prompt builder: persona, Libyan dialect rules, owner's taught rules, memory, blind-mode section,
  call manners (weak line, silence markers, goodbye → `end_call`), `liveSetup()` / `callSetup()`.
- `AssistantTools.php` — every tool, always scoped to the session's own user (never trusts ids from the model).
- `AssistantSettings.php` — admin-editable settings (agents, voices, photos, opening lines, limits, style rules, offers).
- `AssistantMemory.php` — per-customer notes (`assistant_memories`), "last chat was X ago".
- `AssistantKnowledge.php` + `resources/assistant/team_knowledge.md` — app how-tos served by the `app_help` tool.
- `AssistantCalls.php` — outbound calls the team places to stores/customers (FCM ring, answer window, retry, voice note, recording upload).
- `AssistantTeachCalls.php` — owner teaches the team by a live voice call from the admin web.
- `AssistantTransfer.php` — «نبي نكلم يوسف»: hand the conversation to another agent (new session with `transfer_from`).
- Controllers: `app/Http/Controllers/Api/SupportAssistantController.php` (customer), `SupportAssistantAdminController.php`,
  `TeamCallController.php`, `TeamCallAdminController.php`, `TeachCallAdminController.php`. Routes in `routes/api.php`
  (search `assistant`). Named per-account rate limiters in `app/Providers/RouteServiceProvider.php`.
- Tests: `tests/Feature/SupportAssistant*Test.php`, `TeamCallTest.php`, `BlindMode*Test.php`, `SupportTeamRoundTest.php`.

**Start / end:** `POST /api/assistant/sessions {agent_id, mode: call|text, lat, lng, platform}` → limit checks
(per-user daily sessions, global daily sessions, allowlist while on the free key) → session row → token. `POST …/end` stores
seconds, the usage metadata Google sent (`usageMetadata` per turn), the transcript, closes the session.

**Keys and quotas — what we do, and what we refuse:**
- One server key in `.env`. Limits we enforce ourselves: `per_user_daily_sessions` (30), `global_daily_sessions` (300),
  `call_max_seconds`, per-route per-account rate limits, and an **allowlist** of accounts while the key is on the free tier
  (`paid_key=false`), because on the free tier Google may use the content to improve its products — real customers' voices
  must not go there.
- Text: on 429/503 the server tries the next model in `text_fallbacks` after `retry_pause_ms`.
- **We do NOT rotate several Google accounts/projects/keys to stay under the free limits.** That is circumvention of Google's
  quotas, against the Gemini API terms, and it gets projects suspended. The professional path: enable billing on ONE project,
  set a budget alert and a hard daily cap (Cloud Console → Billing → Budgets + API quota caps), and keep our own per-user/day
  limits. Costs we measured: a Live call minute ≈ $0.02; one TTS voice note ≈ $0.003.

## 3. Tools / function calling

- Declared in the locked setup (`AssistantPrompt::tools()`), Gemini schema (`type: OBJECT`, `properties`, `required`).
- Live flow: Google sends `toolCall.functionCalls[]` → the phone POSTs each to `/api/assistant/sessions/{id}/tool` → the server
  runs it against the session's cart/user and returns JSON → the phone sends
  `{"toolResponse":{"functionResponses":[{"id","name","response":{…}}]}}`.
- Some tools are handled on the phone only (no server round trip): `end_call` (hang up after the last words have played),
  `recharge_card` (open the phone's recharge). The server still answers them for old app builds.
- Our tools: `search_catalog`, `get_menu`, `set_cart`, `set_mode`, `get_addresses`, `set_address`, `set_payment`, `confirm_order`
  (the app then opens its own checkout with the cart: the model never places the order alone), `find_rentals`,
  `rental_availability`, `book_rental`, `pay_rental` (only after the customer said the amount), `find_cards`, `buy_card`
  (result never contains card PINs), `remember`/`forget` (memory), `app_help`, `transfer_to`, `set_blind_mode`, `end_call`.
- Knowledge: short system prompt + `app_help {topic}` for long how-tos (keeps the prompt small and cheap) + owner's taught rules
  (`style_rules`: avoid / say / know) + per-customer memory notes + "time since last chat".
- Privacy: phone numbers, card numbers, PINs never go to the model; tools return opaque refs.

## 4. Admin

Admin repo `unified-admin`: `app/Http/Controllers/SupportTeamController.php`, `TeamCallsController.php`,
`TeamVoiceTeachController.php`, `app/Support/SupportTeam.php`, views `resources/views/support_team/*`, mobile `resources/views/m/*`.
- Agents: name, gender, photo, Gemini voice, on/off; opening lines with `{name}`/`{agent}`; blind-mode opening.
- Limits (daily per user / global, call max seconds), allowlist, paid-key switch, recording retention, busy-percent for transfers.
- «علّم الفريق»: style rules (avoid/say/know) and knowledge notes; «كلّم سارة» text chat with an agent that learns;
  «كلّم الفريق بالصوت» = a live voice call from the browser (getUserMedia + AudioWorklet 16 kHz up, 24 kHz playback) that saves
  what the owner teaches through tools.
- Logs: sessions with transcript, tool log, usage tokens, seconds; outbound calls with recordings (signed 30-min URLs), alerts
  with web push.

## 5. App (Flutter)

Customer app `unified-customer`:
- `lib/app/support_assistant/assistant_call_controller.dart` (the call), `live_protocol.dart` (frames, parsing, `echoGate`,
  `PlaybackClock`, caption log), `call_audio.dart` (method/event channel to native audio), `assistant_call_screen.dart`,
  `team_call_ringer.dart` (incoming calls), `mic_boost.dart`, `assistant_models.dart` (incl. `AssistantTransfer`),
  `lib/app/voice_wake/*` (in-app «يا أطلب» listener + spoken overlay), `lib/app/blind_mode/*`.
- Native audio, **no Flutter audio package for the stream**: iOS `ios/Runner/AppDelegate.swift` class `CallAudio`
  (AVAudioEngine with **VoiceProcessingIO** = hardware echo cancellation; `AVAudioSession` `.playAndRecord` + `.voiceChat`,
  Bluetooth allowed; ring loop and ambience on their own player nodes in the SAME engine so the echo canceller hears them);
  Android `android/app/src/main/kotlin/.../CallAudio.kt` (AudioRecord `VOICE_COMMUNICATION` + AcousticEchoCanceler/NoiseSuppressor,
  AudioTrack, `MODE_IN_COMMUNICATION`), `CallService.kt` (foreground service type microphone), `CallRecorder.kt` (AAC m4a of
  both voices). Packages: `web_socket_channel`, `record` (only to ask the mic permission). Speech recognition for the wake word is native (SFSpeechRecognizer / Android SpeechRecognizer), no package.
- iOS: `UIBackgroundModes` audio (call continues in background), `NSMicrophoneUsageDescription`, speech recognition text for the
  wake word.

## 6. Pitfalls we hit (and fixes)

1. **`{}` vs `[]`**: PHP `json_decode(..., true)` turns `{}` into `[]`. Google then refuses the setup (socket closes at once) or a
   functionCall with empty args sent back → HTTP 400. Fix: keep objects (`stdClass`) everywhere a Live setup or function args
   pass through PHP (API `GeminiClient::modelContent`, admin proxy `TeamVoiceTeachController`).
2. **Rings swallowed** at call start: the audio route change restarts the engine and drops scheduled buffers → loop the ring
   natively and reschedule after every engine restart.
3. **Agent hears itself / stops talking**: play everything (voice, ring, ambience) through the one echo-cancelled output; plus a
   light client `echoGate` only while audio is really audible.
4. **Phone far from the mouth**: client gain up to 4× with a soft knee (`mic_boost.dart`) + VAD `END_SENSITIVITY_LOW`, 800 ms.
5. **Silence**: after the agent finished and 12 s of silence the phone sends a hidden text `[SILENCE_1]` → «ألو يا <name>، انت معايا؟»;
   10 s more → `[SILENCE_2]` → goodbye + `end_call`; the phone hangs up itself 12 s later as a safety net.
6. **Goodbye**: `end_call` handled on the phone; hang up only after the last words have played (or 10 s max).
7. **Android back button killed the call** (finished the Flutter activity) → move to background during a call.
8. **Rate limits keyed per IP** behind mobile carrier NAT → 429s for normal users; key limits per account.
9. **Dialect**: the model drifts to Egyptian/Tunisian/Fusha unless the prompt bans words explicitly and gives local examples; the
   owner teaches more by voice.
10. **Free tier privacy**: allowlist only until billing is on.

## 7. Billing

We do **not** charge customers per minute; the team is a free support channel. We log usage (tokens per session, seconds) for
cost tracking and enforce daily caps. If you charge per minute from a wallet: reserve a hold at start (max minutes × price),
settle on `/end` from server-measured seconds (not the client's), refund the rest, and make it idempotent per session.
