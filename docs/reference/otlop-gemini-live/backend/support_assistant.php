<?php

/*
|--------------------------------------------------------------------------
| «فريق دعم أطلب» — the support-team assistant (text, voice notes, live calls)
|--------------------------------------------------------------------------
| The Gemini key lives ONLY here (API server .env, GEMINI_ASSISTANT_KEY), is sent to Google in the x-goog-api-key header and is
| never returned, logged or stored. Everything the owner changes (on/off, allowlist, limits, team) is the `support_assistant`
| Setting row, edited from Admin; see App\Services\SupportAssistant\AssistantSettings for the defaults.
| Read through config() only: never `php artisan config:cache` on this API.
*/
return [
    'key' => env('GEMINI_ASSISTANT_KEY', ''),
    'base_url' => 'https://generativelanguage.googleapis.com',
    'ws_url' => 'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained',
    // seconds for one Google request (text model / token); the live call itself runs phone <-> Google
    'timeout' => 25,
    // landmarks near an address (OpenStreetMap: photon for amenities, nominatim for the street)
    'places' => [
        'photon_url' => 'https://photon.komoot.io/reverse',
        'nominatim_url' => 'https://nominatim.openstreetmap.org/reverse',
        'timeout' => 5,
        'radius_m' => 700,
        'cache_days' => 30,
        'user_agent' => 'OtlopSupportAssistant/1.0',
    ],
    // an open session older than this can no longer be used (tools/messages); the app starts a new one
    'session_hours' => 3,
    // the searchable card list is rebuilt at most this often (prices are re-read from the database on every cart change)
    'catalog_cache_seconds' => 120,
    // conversations are kept (the chat screen shows them again, the team remembers the last one); habits notes have no expiry
    'keep_days' => 180,
    // text-mode models tried in order after the configured text_model when Google answers 503/429 or nothing (free tier)
    'retry_pause_ms' => 1200,
    // the team member's voice in Admin's «كلّم سارة» and the missed-call voice notes
    'tts_model' => 'gemini-3.1-flash-tts-preview',
    'text_fallbacks' => ['gemini-flash-lite-latest', 'gemini-3.5-flash', 'gemini-flash-latest'],
    // v3 ringtone uploads: the length is read with ffprobe when the server has it, else with AudioDuration's own header readers
    'ffprobe' => (bool) env('ASSISTANT_FFPROBE', true),
    'ffprobe_path' => env('ASSISTANT_FFPROBE_PATH', ''),
];
