<?php

return [
    'api_version' => env('CHATFLEX_API_VERSION', 'v1'),
    'ai_provider' => env('CHATFLEX_AI_PROVIDER', 'mock'),
    'features' => [
        'realtime_voice' => env('CHATFLEX_FEATURE_REALTIME_VOICE', false),
        'employee_agents' => env('CHATFLEX_FEATURE_EMPLOYEE_AGENTS', false),
        'desktop_tools' => env('CHATFLEX_FEATURE_DESKTOP_TOOLS', false),
    ],
];
