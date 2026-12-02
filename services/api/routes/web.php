<?php

use App\Http\Controllers\AdminAiSettingsController;
use App\Http\Controllers\AdminSessionController;
use App\Http\Controllers\Api\V1\DemoInvoiceController;
use App\Http\Controllers\Api\V1\ModelCatalogController;
use App\Http\Middleware\EnsureAdminSession;
use App\Http\Middleware\RequireAdminHttps;
use Illuminate\Session\Middleware\AuthenticateSession;
use Illuminate\Support\Facades\Route;

Route::get('/', function () {
    return view('welcome');
});

Route::prefix('admin')->middleware(RequireAdminHttps::class)->group(function () {
    Route::get('/auth/csrf', [AdminSessionController::class, 'csrf'])->middleware('throttle:60,1');
    Route::post('/auth/login', [AdminSessionController::class, 'login'])->middleware('throttle:5,1');
    Route::middleware([EnsureAdminSession::class, AuthenticateSession::class, 'throttle:60,1'])->group(function () {
        Route::get('/auth/me', [AdminSessionController::class, 'me']);
        Route::post('/auth/logout', [AdminSessionController::class, 'logout']);
        Route::get('/api/models', ModelCatalogController::class);
        Route::get('/api/ai-settings', [AdminAiSettingsController::class, 'show']);
        Route::put('/api/ai-settings', [AdminAiSettingsController::class, 'update'])->middleware('throttle:10,1');
        Route::get('/api/operations', [DemoInvoiceController::class, 'index']);
    });
});
