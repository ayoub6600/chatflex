<?php

return [
    'api_version' => env('CHATFLEX_API_VERSION', 'v1'),
    'ai_provider' => env('CHATFLEX_AI_PROVIDER', 'mock'),
    // Dinar prices of dollar-priced plans are rounded up to this many thousandths (500 = half a dinar).
    'pricing' => [
        'round_up_minor' => (int) env('CHATFLEX_PRICE_ROUND_UP_MINOR', 500),
        // Public Telegram channels read every minute for the parallel-market cash rate (changeable in the admin panel).
        'telegram_feed' => (bool) env('CHATFLEX_LYD_TELEGRAM_FEED', true),
        'telegram_channels' => env('CHATFLEX_LYD_TELEGRAM_CHANNELS', 'dollar_ly,lydollar'),
    ],
    'plans_enforced' => (bool) env('CHATFLEX_PLANS_ENFORCED', false),
    'allow_admin_live_activation' => env('CHATFLEX_ALLOW_ADMIN_LIVE_AI', false),
    // Natural voice for spoken replies. Empty provider = the phone's own voice.
    'speech' => [
        'provider' => env('CHATFLEX_SPEECH_PROVIDER', ''),
        'azure' => [
            'key' => env('AZURE_SPEECH_KEY'),
            'region' => env('AZURE_SPEECH_REGION'),
            'voice' => env('CHATFLEX_AZURE_VOICE', 'ar-LY-ImanNeural'),
        ],
        // ChatFlex's own open-source voice (services/voice). The token is shared only with that service.
        'chatterbox' => [
            // The GPU (Modal) for paying accounts within their voice minutes.
            'url' => env('CHATFLEX_VOICE_URL'),
            // The free CPU servers, comma-separated, for everyone else.
            'standard_urls' => env('CHATFLEX_VOICE_STANDARD_URLS', ''),
            'token' => env('CHATFLEX_VOICE_TOKEN'),
            'voice' => env('CHATFLEX_VOICE_SPEAKER', 'female'),
            'timeout' => (int) env('CHATFLEX_VOICE_TIMEOUT', 90),
        ],
        // Optional voice for subscribers within their minutes; falls back to 'provider'.
        'premium_provider' => env('CHATFLEX_SPEECH_PREMIUM_PROVIDER'),
        'gemini' => [
            'key' => env('GEMINI_API_KEY'),
            'free_project_confirmed' => (bool) env('CHATFLEX_GEMINI_FREE_PROJECT_CONFIRMED', false),
        ],
        'greeting' => env('CHATFLEX_VOICE_GREETING', 'أهلا! كيف حالك اليوم؟ شن الجو عندك؟ أنا شات فليكس، مساعدك الذكي. كيف نقدر نساعدك اليوم؟'),
        // Voice conversation seconds a day for accounts without an active subscription.
        'free_voice_seconds' => (int) env('CHATFLEX_VOICE_FREE_SECONDS', 180),
        'platform_daily_limit' => (int) env('CHATFLEX_SPEECH_PLATFORM_DAILY_LIMIT', 400),
        'account_daily_limit' => (int) env('CHATFLEX_SPEECH_ACCOUNT_DAILY_LIMIT', 60),
    ],
    'account_mail' => [
        'enabled' => env('CHATFLEX_ACCOUNT_MAIL_ENABLED', false),
        'app_url' => env('CHATFLEX_PUBLIC_APP_URL'),
    ],
    // Apple push notifications with a token-based key (.p8). Empty = notifications off.
    'apns' => [
        'key_id' => env('APNS_KEY_ID'),
        'team_id' => env('APNS_TEAM_ID'),
        'key_path' => env('APNS_KEY_PATH'),
        'bundle_id' => env('APNS_BUNDLE_ID', 'com.chatflex.chatflexCustomer'),
    ],
    'openrouter_free' => [
        'api_key' => env('OPENROUTER_API_KEY'),
        'model' => env('CHATFLEX_OPENROUTER_FREE_MODEL', 'openrouter/free'),
        // Used for messages with a photo; the free router picks a free model that can see images.
        'vision_model' => env('CHATFLEX_OPENROUTER_VISION_MODEL', 'openrouter/free'),
        'max_output_tokens' => (int) env('CHATFLEX_OPENROUTER_MAX_OUTPUT_TOKENS', 512),
    ],
    'deepseek' => [
        'api_key' => env('DEEPSEEK_API_KEY'),
        'model' => env('CHATFLEX_DEEPSEEK_MODEL', 'deepseek-flash'),
    ],
    // Amazon Bedrock (Nova 2 Lite by default), used by the Plus tier. Pay per use: nothing is billed until a subscriber chats.
    'bedrock' => [
        'api_key' => env('AWS_BEARER_TOKEN_BEDROCK'),
        'region' => env('CHATFLEX_BEDROCK_REGION', 'us-east-1'),
        'model' => env('CHATFLEX_BEDROCK_MODEL', 'global.amazon.nova-2-lite-v1:0'),
    ],
    // Customers without a plan only ever reach free models, so the free tier costs nothing.
    'free_tier_free_models_only' => (bool) env('CHATFLEX_FREE_TIER_FREE_MODELS_ONLY', true),
    // Comma-separated providers tried in order when the active one fails, e.g. "openrouter_free".
    'ai_fallbacks' => env('CHATFLEX_AI_FALLBACKS', ''),
    'openai' => [
        'api_key' => env('OPENAI_API_KEY'),
        'model' => env('CHATFLEX_OPENAI_MODEL'),
        'max_output_tokens' => (int) env('CHATFLEX_OPENAI_MAX_OUTPUT_TOKENS', 512),
    ],
    'updates' => [
        'android' => ['min_build' => (int) env('CHATFLEX_ANDROID_MIN_BUILD', 0), 'url' => env('CHATFLEX_ANDROID_UPDATE_URL')],
        'ios' => ['min_build' => (int) env('CHATFLEX_IOS_MIN_BUILD', 0), 'url' => env('CHATFLEX_IOS_UPDATE_URL')],
        'macos' => ['min_build' => (int) env('CHATFLEX_MACOS_MIN_BUILD', 0), 'url' => env('CHATFLEX_MACOS_UPDATE_URL')],
        'windows' => ['min_build' => (int) env('CHATFLEX_WINDOWS_MIN_BUILD', 0), 'url' => env('CHATFLEX_WINDOWS_UPDATE_URL')],
    ],
    'features' => [
        'realtime_voice' => env('CHATFLEX_FEATURE_REALTIME_VOICE', false),
        'employee_agents' => env('CHATFLEX_FEATURE_EMPLOYEE_AGENTS', false),
        'desktop_tools' => env('CHATFLEX_FEATURE_DESKTOP_TOOLS', false),
    ],
];
