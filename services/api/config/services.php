<?php

return [

    /*
    |--------------------------------------------------------------------------
    | Third Party Services
    |--------------------------------------------------------------------------
    |
    | This file is for storing the credentials for third party services such
    | as Resend, Postmark, AWS, and more. This file provides the de facto
    | location for this type of information, allowing packages to have
    | a conventional file to locate the various service credentials.
    |
    */

    'postmark' => [
        'key' => env('POSTMARK_API_KEY'),
    ],

    'resend' => [
        'key' => env('RESEND_API_KEY'),
    ],

    'ses' => [
        'key' => env('AWS_ACCESS_KEY_ID'),
        'secret' => env('AWS_SECRET_ACCESS_KEY'),
        'region' => env('AWS_DEFAULT_REGION', 'us-east-1'),
    ],

    'slack' => [
        'notifications' => [
            'bot_user_oauth_token' => env('SLACK_BOT_USER_OAUTH_TOKEN'),
            'channel' => env('SLACK_BOT_USER_DEFAULT_CHANNEL'),
        ],
    ],

    // Public OAuth client identifiers only (no secrets). ID tokens are verified
    // against the provider's published keys and must name one of these audiences.
    'google' => [
        'ios_client_id' => env('CHATFLEX_GOOGLE_IOS_CLIENT_ID'),
        'web_client_id' => env('CHATFLEX_GOOGLE_WEB_CLIENT_ID'),
    ],

    'apple' => [
        // iOS app bundle id once the Sign in with Apple capability is enabled.
        'bundle_id' => env('CHATFLEX_APPLE_BUNDLE_ID'),
        // Services ID used by the web app, and its registered return URL.
        'web_service_id' => env('CHATFLEX_APPLE_WEB_SERVICE_ID'),
        'web_redirect_uri' => env('CHATFLEX_APPLE_WEB_REDIRECT_URI'),
    ],

];
