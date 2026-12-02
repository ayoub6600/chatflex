<?php

return [
    'paths' => ['api/*', 'admin/*'],
    'allowed_methods' => ['GET', 'POST', 'PUT', 'OPTIONS'],
    'allowed_origins' => array_values(array_filter(explode(',', env('CHATFLEX_WEB_ORIGINS', env('APP_ENV') === 'local' ? 'http://127.0.0.1:8086,http://localhost:8086,http://localhost:51349' : '')))),
    'allowed_origins_patterns' => [],
    'allowed_headers' => ['Content-Type', 'Accept', 'X-CSRF-TOKEN', 'X-Requested-With', 'Authorization'],
    'exposed_headers' => [],
    'max_age' => 0,
    'supports_credentials' => true,
];
