<?php

use App\Http\Controllers\AdminAiSettingsController;
use App\Http\Controllers\AdminBillingController;
use App\Http\Controllers\AdminSessionController;
use App\Http\Controllers\AdminTeachingController;
use App\Http\Controllers\Api\V1\DemoInvoiceController;
use App\Http\Controllers\Api\V1\ModelCatalogController;
use App\Http\Middleware\EnsureAdminSession;
use App\Http\Middleware\RequireAdminHttps;
use Illuminate\Session\Middleware\AuthenticateSession;
use Illuminate\Support\Facades\Route;

Route::get('/', function () {
    // Production releases ship the Flutter customer app under public/app.
    return is_file(public_path('app/index.html')) ? redirect('/app/') : view('welcome');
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
        Route::get('/api/teaching/escalations', [AdminTeachingController::class, 'escalations']);
        Route::post('/api/teaching/escalations/{id}/answer', [AdminTeachingController::class, 'answer'])->whereNumber('id')->middleware('throttle:30,1');
        Route::post('/api/teaching/escalations/{id}/dismiss', [AdminTeachingController::class, 'dismiss'])->whereNumber('id')->middleware('throttle:30,1');
        Route::get('/api/teaching/lessons', [AdminTeachingController::class, 'lessons']);
        Route::post('/api/teaching/lessons', [AdminTeachingController::class, 'storeLesson'])->middleware('throttle:30,1');
        Route::put('/api/teaching/lessons/{id}', [AdminTeachingController::class, 'updateLesson'])->whereNumber('id')->middleware('throttle:30,1');
        Route::get('/api/teaching/export', [AdminTeachingController::class, 'export']);
        Route::get('/api/teaching/samples', [AdminTeachingController::class, 'samples']);
        Route::put('/api/teaching/samples/{id}', [AdminTeachingController::class, 'updateSample'])->whereNumber('id')->middleware('throttle:30,1');
        Route::get('/api/billing/plans', [AdminBillingController::class, 'plans']);
        Route::post('/api/billing/plans', [AdminBillingController::class, 'storePlan']);
        Route::put('/api/billing/plans/{id}', [AdminBillingController::class, 'updatePlan'])->whereNumber('id');
        Route::get('/api/billing/cards', [AdminBillingController::class, 'cards']);
        Route::post('/api/billing/cards', [AdminBillingController::class, 'generateCards'])->middleware('throttle:10,1,billing-cards');
        Route::post('/api/billing/grants', [AdminBillingController::class, 'grant']);
    });
});
