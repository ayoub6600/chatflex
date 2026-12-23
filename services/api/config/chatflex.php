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
    // Gemini Live voice calls: the phone talks to Google directly with a single-use token
    // whose setup (prompt, voice, voice detection) is locked by the server. Uses the same
    // AI Studio key as the Gemini voice (chatflex.speech.gemini.key).
    'live' => [
        'enabled' => (bool) env('CHATFLEX_LIVE_ENABLED', false),
        'model' => env('CHATFLEX_LIVE_MODEL', 'gemini-3.8-live'),
        'voice' => env('CHATFLEX_LIVE_VOICE', 'Sulafat'),
        // false = free AI Studio tier: Google may use the content, so only the owner and the
        // listed testers may call. true = billing is on: every customer within their minutes.
        'paid_key' => (bool) env('CHATFLEX_LIVE_PAID_KEY', false),
        'allow_emails' => env('CHATFLEX_LIVE_ALLOW_EMAILS', ''),
        'max_seconds' => (int) env('CHATFLEX_LIVE_MAX_SECONDS', 600),
        // How long a pause ends the person's turn. Shorter = faster replies; too short cuts them off.
        'silence_ms' => (int) env('CHATFLEX_LIVE_SILENCE_MS', 700),
        // A call may reconnect this many times after Google's ~10-minute connection limit.
        'max_resumes' => (int) env('CHATFLEX_LIVE_MAX_RESUMES', 5),
        'user_daily_sessions' => (int) env('CHATFLEX_LIVE_USER_DAILY_SESSIONS', 20),
        'global_daily_sessions' => (int) env('CHATFLEX_LIVE_GLOBAL_DAILY_SESSIONS', 300),
        'base_url' => 'https://generativelanguage.googleapis.com',
        'ws_url' => 'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained',
    ],
    // Google Play closed testing: testers join this Google Group, which is attached to the closed track.
    'play_testing' => [
        'group_url' => env('CHATFLEX_PLAY_TESTERS_GROUP_URL', ''),
        'opt_in_url' => env('CHATFLEX_PLAY_OPT_IN_URL', 'https://play.google.com/apps/testing/com.chatflex.chatflex_customer'),
        'store_url' => env('CHATFLEX_PLAY_STORE_URL', 'https://play.google.com/store/apps/details?id=com.chatflex.chatflex_customer'),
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
    // Photos: Gemini Flash answers the owner always, and paid plans only when the Gemini key has
    // billing (chatflex.live.paid_key), because the free AI Studio tier may use what it sees.
    'vision' => [
        'gemini_model' => env('CHATFLEX_VISION_GEMINI_MODEL', 'gemini-3.8-flash'),
        'gemini_timeout_seconds' => (int) env('CHATFLEX_VISION_GEMINI_TIMEOUT', 15),
        'gemini_for_paid' => (bool) env('CHATFLEX_VISION_GEMINI_FOR_PAID', env('CHATFLEX_LIVE_PAID_KEY', false)),
    ],
    'openrouter_free' => [
        'api_key' => env('OPENROUTER_API_KEY'),
        'model' => env('CHATFLEX_OPENROUTER_FREE_MODEL', 'openrouter/free'),
        // Used for messages with a photo; the free router picks a free model that can see images.
        'vision_model' => env('CHATFLEX_OPENROUTER_VISION_MODEL', 'openrouter/free'),
        'max_output_tokens' => (int) env('CHATFLEX_OPENROUTER_MAX_OUTPUT_TOKENS', 512),
        // Tries per message; the free router picks another model each time.
        'attempts' => (int) env('CHATFLEX_OPENROUTER_ATTEMPTS', 3),
        // Live (streamed) replies: seconds a free model gets to start writing, and to finish trying,
        // before the fallback provider (DeepSeek) answers instead.
        'first_token_seconds' => (float) env('CHATFLEX_FREE_FIRST_TOKEN_SECONDS', 2),
        'budget_seconds' => (float) env('CHATFLEX_FREE_BUDGET_SECONDS', 3),
    ],
    // «ابحث في الويب»: Gemini grounding with Google Search on the voice key (same free-tier rules as live).
    // Extensions: the Libyan tools (dollar, prayer times, weather) need no key.
    'tools' => [
        'enabled' => (bool) env('CHATFLEX_TOOLS_ENABLED', true),
    ],
    // «مهام تخدم وحدها» + «المتصفح الذكي»: long jobs the server works on from the scheduler.
    'agent_tasks' => [
        'enabled' => (bool) env('CHATFLEX_AGENT_TASKS', true),
        'free_daily' => (int) env('CHATFLEX_AGENT_TASKS_FREE_DAILY', 2),
        'paid_daily' => (int) env('CHATFLEX_AGENT_TASKS_PAID_DAILY', 10),
        'owner_daily' => (int) env('CHATFLEX_AGENT_TASKS_OWNER_DAILY', 30),
        'max_load_per_core' => (float) env('CHATFLEX_AGENT_TASKS_MAX_LOAD', 0.7),
    ],

    // «سوق اليوم»: dollar (our Telegram feed), gold (world price, free, no key) and Brega fuel prices.
    'market' => [
        'enabled' => (bool) env('CHATFLEX_MARKET_ENABLED', true),
        'gold_url' => env('CHATFLEX_GOLD_URL', 'https://api.gold-api.com/price/XAU'),
        'gold_refresh_minutes' => (int) env('CHATFLEX_GOLD_REFRESH_MINUTES', 10),
        // Libyan shops sell above the world price; the owner can add a percentage here.
        'gold_premium_percent' => (float) env('CHATFLEX_GOLD_PREMIUM_PERCENT', 0),
        // State prices (thousandths of a dinar). Change here when Brega's prices change.
        'fuel' => [
            ['code' => 'petrol', 'name_ar' => 'بنزين', 'name_en' => 'Petrol', 'unit_ar' => 'لتر', 'unit_en' => 'liter', 'price_milli' => (int) env('CHATFLEX_FUEL_PETROL_MILLI', 150)],
            ['code' => 'diesel', 'name_ar' => 'نافطة (ديزل)', 'name_en' => 'Diesel', 'unit_ar' => 'لتر', 'unit_en' => 'liter', 'price_milli' => (int) env('CHATFLEX_FUEL_DIESEL_MILLI', 150)],
            ['code' => 'gas', 'name_ar' => 'كوشة غاز', 'name_en' => 'Gas cylinder', 'unit_ar' => 'أسطوانة', 'unit_en' => 'cylinder', 'price_milli' => (int) env('CHATFLEX_FUEL_GAS_MILLI', 0)],
        ],
    ],
    // Plugins that use the customer's own account (OAuth): each shows "soon" until its keys are set.
    'plugins' => [
        'google' => [
            'client_id' => env('CHATFLEX_GOOGLE_WEB_CLIENT_ID'),
            'client_secret' => env('CHATFLEX_GOOGLE_WEB_CLIENT_SECRET'),
        ],
        'canva' => [
            'client_id' => env('CHATFLEX_CANVA_CLIENT_ID'),
            'client_secret' => env('CHATFLEX_CANVA_CLIENT_SECRET'),
        ],
        'timezone' => env('CHATFLEX_PLUGINS_TIMEZONE', 'Africa/Tripoli'),
    ],
    // «أرقام مستضافة»: a merchant's number is added to ChatFlex's own WhatsApp Business account
    // (verified «الجدار التقني» portfolio, our Meta billing). Shows "soon" until these are set.
    'meta' => [
        'app_id' => env('CHATFLEX_META_APP_ID'),
        'app_secret' => env('CHATFLEX_META_APP_SECRET'),
        'verify_token' => env('CHATFLEX_META_WEBHOOK_VERIFY_TOKEN'),
        'graph_version' => env('CHATFLEX_META_GRAPH_VERSION', 'v21.0'),
    ],
    'whatsapp' => [
        'waba_id' => env('CHATFLEX_WHATSAPP_WABA_ID'),
        'token' => env('CHATFLEX_WHATSAPP_TOKEN'),
        'app_secret' => env('CHATFLEX_META_APP_SECRET'),
        'verify_token' => env('CHATFLEX_META_WEBHOOK_VERIFY_TOKEN'),
        'graph_version' => env('CHATFLEX_META_GRAPH_VERSION', 'v21.0'),
        'template_units' => (int) env('CHATFLEX_WHATSAPP_TEMPLATE_UNITS', 10),
        // «يخدم في الزوز»: Meta's Embedded Signup for a number that stays in the WhatsApp Business app
        // (coexistence). The configuration ID comes from Facebook Login for Business in the Meta app.
        'app_id' => env('CHATFLEX_META_APP_ID'),
        'signup_config_id' => env('CHATFLEX_WHATSAPP_SIGNUP_CONFIG_ID'),
    ],
    // «وضع الدراسة»: recorded lectures and the tutors marketplace.
    'study' => [
        'transcribe_model' => env('CHATFLEX_TRANSCRIBE_MODEL', 'whisper-1'),
        // A lecture costs one message for each started block of this many minutes.
        'lecture_block_minutes' => (int) env('CHATFLEX_LECTURE_BLOCK_MINUTES', 15),
        // Free accounts (no paid messages) may send lectures up to this long.
        'free_lecture_minutes' => (int) env('CHATFLEX_FREE_LECTURE_MINUTES', 15),
        'lectures_per_day' => (int) env('CHATFLEX_LECTURES_PER_DAY', 3),
        'tutor_commission_percent' => (float) env('CHATFLEX_TUTOR_COMMISSION_PERCENT', 15),
    ],
    'search' => [
        'enabled' => (bool) env('CHATFLEX_SEARCH_ENABLED', true),
        'model' => env('CHATFLEX_SEARCH_MODEL', 'gemini-3.8-flash'),
        // Google gives 5,000 free searches a month; stay under it.
        'monthly_limit' => (int) env('CHATFLEX_SEARCH_MONTHLY_LIMIT', 4500),
        // «ورّيني»: real pictures from the whole web (Brave gives about 1,000 free searches a month).
        'brave_key' => env('CHATFLEX_BRAVE_SEARCH_KEY'),
    ],
    // «اصنع لي صورة»: «نانو ليبو» first when it is set up, then Pollinations (free, no key needed; a free key
    // from enter.pollinations.ai lifts the per-server limit). Gemini's image model (Nano Banana, pay per picture,
    // CHATFLEX_IMAGE_GEMINI=true) only draws for plan pictures and the owner: hard jobs first, else when Libo fails.
    // «ديرلي PDF / باوربوينت / محاكي»: files made from the chat, per customer per day (the owner has no limit).
    'files' => [
        'daily_per_user' => (int) env('CHATFLEX_FILES_DAILY_PER_USER', 10),
    ],
    'images' => [
        'daily_per_user' => (int) env('CHATFLEX_IMAGE_DAILY_PER_USER', 5),
        // Free messages for last week's best snake player (the game played while a picture is drawn).
        'snake_prize' => (int) env('CHATFLEX_SNAKE_PRIZE', 50),
        'pollinations_key' => env('CHATFLEX_POLLINATIONS_KEY'),
        'gemini' => (bool) env('CHATFLEX_IMAGE_GEMINI', false),
        'gemini_model' => env('CHATFLEX_IMAGE_GEMINI_MODEL', 'gemini-3.1-flash-image'),
        // Google bills each Nano Banana picture (no wallet to top up); this is our own estimate for the console.
        'gemini_cost_usd' => (float) env('CHATFLEX_IMAGE_GEMINI_COST_USD', 0.04),
        // Optional monthly ceiling for Nano Banana in USD: the console warns near it (0 = no ceiling).
        'gemini_monthly_budget_usd' => (float) env('CHATFLEX_IMAGE_GEMINI_MONTHLY_BUDGET_USD', 0),
        // «نانو ليبو»: our own picture model (FLUX.2 klein 4B + Libyan LoRA, tools/nano_libo). Tried first when set.
        'nano_libo' => [
            'url' => env('CHATFLEX_NANO_LIBO_URL'),
            'key' => env('CHATFLEX_NANO_LIBO_KEY'),
            // GPU seconds per picture × GPU price; an estimate for the console.
            'cost_usd' => (float) env('CHATFLEX_NANO_LIBO_COST_USD', 0.002),
            // Seconds a sleeping GPU gets to wake for a job that needs the customer's photo.
            'wake_seconds' => (float) env('CHATFLEX_NANO_LIBO_WAKE_SECONDS', 125),
            // Every trained LoRA lives in this private Hugging Face repo as nano-libo-v{N}.safetensors.
            'hf_repo' => env('CHATFLEX_NANO_LIBO_HF_REPO'),
            'hf_token' => env('CHATFLEX_HF_TOKEN'),
            'base_model' => env('CHATFLEX_NANO_LIBO_BASE_MODEL', 'black-forest-labs/FLUX.2-klein-base-4B'),
            // The approved LoRA drawn on fal when our own GPU does not answer (Cloudflare has no LoRA for pictures).
            'fal' => [
                'key' => env('CHATFLEX_FAL_KEY'),
                'model' => env('CHATFLEX_NANO_LIBO_FAL_MODEL', 'fal-ai/flux-2/klein/4b/lora'),
                'scale' => (float) env('CHATFLEX_NANO_LIBO_FAL_SCALE', 1.0),
                // fal stops for the day (UTC) once this much was spent; 0 turns it off.
                'daily_usd' => (float) env('CHATFLEX_NANO_LIBO_FAL_DAILY_USD', 0.5),
                // fal's price per megapixel for this model.
                'cost_usd' => (float) env('CHATFLEX_NANO_LIBO_FAL_COST_USD', 0.01),
            ],
            // «ساعد ليبو يتعلّم من صوري» → owner review → dataset → LoRA on Kaggle → blind test → approval.
            'training' => [
                // Only pictures drawn by these are kept. Nano Banana (Google) is left out on purpose:
                // its terms do not allow training another model on what it draws.
                'providers' => array_values(array_filter(array_map('trim', explode(',', (string) env('CHATFLEX_NANO_LIBO_TRAIN_PROVIDERS', 'nano_libo,nano_libo_fal,cloudflare,pollinations'))))),
                'min_new_samples' => (int) env('CHATFLEX_NANO_LIBO_TRAIN_MIN_SAMPLES', 200),
                'min_days' => (int) env('CHATFLEX_NANO_LIBO_TRAIN_MIN_DAYS', 14),
                'rank' => (int) env('CHATFLEX_NANO_LIBO_TRAIN_RANK', 16),
                'steps' => (int) env('CHATFLEX_NANO_LIBO_TRAIN_STEPS', 1500),
                'resolution' => (int) env('CHATFLEX_NANO_LIBO_TRAIN_RESOLUTION', 512),
                // The Kaggle notebook proves itself to this server with this token (a Kaggle secret there).
                'token' => env('CHATFLEX_NANO_LIBO_TRAIN_TOKEN'),
                // Optional: with these the server starts the Kaggle notebook itself; without them the owner presses Run on Kaggle.
                'kaggle_username' => env('CHATFLEX_KAGGLE_USERNAME'),
                'kaggle_key' => env('CHATFLEX_KAGGLE_KEY'),
                'kaggle_kernel' => env('CHATFLEX_KAGGLE_KERNEL', 'nano-libo-train'),
                // fal's paid trainer instead of Kaggle: off. fal has no FLUX.2 klein 4B trainer at the moment
                // (withdrawn), so turning this on only stops new runs with a clear reason.
                'fal_trainer' => (bool) env('CHATFLEX_NANO_LIBO_FAL_TRAINER', false),
            ],
        ],
        // Cloudflare Workers AI (FLUX.2 klein 4B): the main picture maker after our own Nano Libo.
        // The free plan gives 10,000 neurons a day (about 95 pictures of 1024x1024), reset at 00:00 UTC.
        'cloudflare' => [
            'account_id' => env('CHATFLEX_CLOUDFLARE_ACCOUNT_ID'),
            'token' => env('CHATFLEX_CLOUDFLARE_AI_TOKEN'),
            'model' => env('CHATFLEX_CLOUDFLARE_IMAGE_MODEL', '@cf/black-forest-labs/flux-2-klein-4b'),
            // Pictures a day (UTC) before the next provider takes over; 90 stays inside the free plan.
            'daily_limit' => (int) env('CHATFLEX_CLOUDFLARE_IMAGE_DAILY_LIMIT', 90),
            // What one 1024x1024 picture would cost on the paid plan; an estimate for the console.
            'cost_usd' => (float) env('CHATFLEX_CLOUDFLARE_IMAGE_COST_USD', 0.0011),
        ],
    ],
    // Invite a friend: the inviter earns this percent of each real payment the friend makes, for this many months.
    // ChatFlex Link (docs/LINKED_APPS.md): our own apps, each shown as "soon" until its base URL is set.
    'links' => [
        // Typed places → coordinates (OpenStreetMap) for apps that need a pickup point.
        'geocode' => (bool) env('CHATFLEX_LINK_GEOCODE', true),
        'apps' => [
            'otlop' => ['base_url' => env('CHATFLEX_LINK_OTLOP_BASE_URL'), 'secret' => env('CHATFLEX_LINK_OTLOP_SECRET')],
            'taxista' => ['base_url' => env('CHATFLEX_LINK_TAXISTA_BASE_URL'), 'secret' => env('CHATFLEX_LINK_TAXISTA_SECRET')],
            'goalmaster' => ['base_url' => env('CHATFLEX_LINK_GOALMASTER_BASE_URL'), 'secret' => env('CHATFLEX_LINK_GOALMASTER_SECRET')],
            'facecar' => ['base_url' => env('CHATFLEX_LINK_FACECAR_BASE_URL'), 'secret' => env('CHATFLEX_LINK_FACECAR_SECRET')],
        ],
    ],
    'referral' => [
        'percent' => (float) env('CHATFLEX_REFERRAL_PERCENT', 1),
        'months' => (int) env('CHATFLEX_REFERRAL_MONTHS', 3),
        // Free extra messages (on top of the 1% share): the friend on joining, the inviter once the friend really chats.
        'friend_messages' => (int) env('CHATFLEX_REFERRAL_FRIEND_MESSAGES', 10),
        'inviter_messages' => (int) env('CHATFLEX_REFERRAL_INVITER_MESSAGES', 20),
        // At most this many friends a month earn the inviter messages, so fake accounts can't farm them.
        'monthly_rewarded_friends' => (int) env('CHATFLEX_REFERRAL_MONTHLY_REWARDED_FRIENDS', 30),
    ],
    // Visitors chat without an account: free models only, capped per day for everyone.
    'guest' => [
        'enabled' => (bool) env('CHATFLEX_GUEST_ENABLED', true),
        'daily_limit' => (int) env('CHATFLEX_GUEST_DAILY_LIMIT', 500),
    ],
    // Voice typing («الإملاء»): a strong engine hears the words, then a short pass fixes them.
    // Groq's Whisper large v3 is free (rate-limited) and never trains on the audio; OpenAI is the
    // paid backup; the free Gemini key only for people allowed on it (Google may read free-tier content).
    'dictation' => [
        'groq_key' => env('GROQ_API_KEY'),
        'groq_model' => env('CHATFLEX_DICTATION_GROQ_MODEL', 'whisper-large-v3'),
        'openai_model' => env('CHATFLEX_DICTATION_OPENAI_MODEL', 'gpt-4o-transcribe'),
        // Seconds of speech a day per account (the owner has no limit).
        'daily_seconds' => (int) env('CHATFLEX_DICTATION_DAILY_SECONDS', 1800),
        // The fixing pass after the customer taps ✓ (DeepSeek, a few hundred tokens).
        'polish' => (bool) env('CHATFLEX_DICTATION_POLISH', true),
    ],
    'deepseek' => [
        'api_key' => env('DEEPSEEK_API_KEY'),
        'model' => env('CHATFLEX_DEEPSEEK_MODEL', 'deepseek-flash'),
        // USD per million tokens (peak price of deepseek-flash, so the console's estimate errs high).
        'input_per_million' => (float) env('CHATFLEX_DEEPSEEK_INPUT_PER_MILLION', 0.3),
        'output_per_million' => (float) env('CHATFLEX_DEEPSEEK_OUTPUT_PER_MILLION', 1.2),
        // The console says «زيد فلوس» when the wallet is below this or would run out within a week.
        'low_balance_usd' => (float) env('CHATFLEX_DEEPSEEK_LOW_BALANCE_USD', 1),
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
    // When the free models fail for a free customer, this provider answers instead (empty = none).
    'free_tier_rescue' => env('CHATFLEX_FREE_TIER_RESCUE', 'deepseek'),
    'openai' => [
        'api_key' => env('OPENAI_API_KEY'),
        'model' => env('CHATFLEX_OPENAI_MODEL'),
        'max_output_tokens' => (int) env('CHATFLEX_OPENAI_MAX_OUTPUT_TOKENS', 512),
    ],
    // Content safety (App Store guideline 1.2). Our own word lists always run; the moderation model runs
    // when OPENAI_API_KEY (text and pictures) or GEMINI_API_KEY (pictures) is set.
    'safety' => [
        'moderation' => (bool) env('CHATFLEX_SAFETY_MODERATION', true),
        'openai_model' => env('CHATFLEX_SAFETY_OPENAI_MODEL', 'omni-moderation-latest'),
        'timeout_seconds' => (int) env('CHATFLEX_SAFETY_TIMEOUT', 8),
        // Refusals in 24 hours that suspend an account automatically (the owner can lift it in the console).
        'suspend_after' => (int) env('CHATFLEX_SAFETY_SUSPEND_AFTER', 10),
        'suspend_after_minors' => (int) env('CHATFLEX_SAFETY_SUSPEND_AFTER_MINORS', 2),
        // Without a picture checker, edits of a customer's own photo (restyle/edit) are turned off.
        'photo_edits_need_check' => (bool) env('CHATFLEX_SAFETY_PHOTO_EDITS_NEED_CHECK', true),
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
