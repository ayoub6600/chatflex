<?php

use App\Http\Controllers\AdminAiSettingsController;
use App\Http\Controllers\AdminBillingController;
use App\Http\Controllers\AdminDictationWordsController;
use App\Http\Controllers\AdminLiboFeedbackController;
use App\Http\Controllers\AdminPronunciationController;
use App\Http\Controllers\AdminSessionController;
use App\Http\Controllers\AdminTeachingController;
use App\Http\Controllers\Api\V1\ChatShareController;
use App\Http\Controllers\Api\V1\DemoInvoiceController;
use App\Http\Controllers\Api\V1\LocationController;
use App\Http\Controllers\Api\V1\ModelCatalogController;
use App\Http\Controllers\Api\V1\WhatsAppController;
use App\Http\Controllers\Console\ActivityController;
use App\Http\Controllers\Console\ConversationsController;
use App\Http\Controllers\Console\ErrorsController;
use App\Http\Controllers\Console\LypayController;
use App\Http\Controllers\Console\NanoLiboController;
use App\Http\Controllers\Console\NanoLiboTrainingController;
use App\Http\Controllers\Console\OverviewController;
use App\Http\Controllers\Console\SafetyReportsController;
use App\Http\Controllers\Console\SalesController;
use App\Http\Controllers\Console\SpendController;
use App\Http\Controllers\Console\SystemController;
use App\Http\Controllers\Console\UnmetRequestsController;
use App\Http\Controllers\Console\UsersController;
use App\Http\Middleware\EnsureAdminSession;
use App\Http\Middleware\RequireAdminHttps;
use Illuminate\Session\Middleware\AuthenticateSession;
use Illuminate\Support\Facades\Route;

// The showcase website, Arabic first. The Flutter customer app lives under /app/.
Route::view('/', 'site.home', ['en' => false])->name('site');
Route::view('/en', 'site.home', ['en' => true])->name('site.en');

// ChatFlex for Windows: the zip the desktop workflow builds, copied to storage/app/downloads on deploy.
Route::get('/windows', function () {
    $file = storage_path('app/downloads/ChatFlex-Windows.zip');
    abort_unless(is_file($file), 404, 'قريب.');

    return response()->download($file, 'ChatFlex-Windows.zip');
})->middleware('throttle:20,1');

// A friend's invite link: opens the web app with the code, which it keeps and enters after sign-up.
Route::get('/i/{code}', function (string $code) {
    return redirect('/app/?ref='.rawurlencode(strtoupper($code)));
})->where('code', '[A-Za-z0-9]{4,12}')->middleware('throttle:60,1');

// «شارك الدردشة»: a shared chat, readable by anyone with the link, with «كمّلها في شات فليكس».
Route::get('/s/{token}', [ChatShareController::class, 'page'])->where('token', '[A-Za-z0-9]{16,32}')->middleware('throttle:60,1');

// Public pages Google and Apple ask for (sign-in consent, App Store).
Route::view('/privacy', 'legal.privacy')->name('privacy');
Route::view('/terms', 'legal.terms')->name('terms');
Route::view('/account/delete', 'legal.delete-account')->name('account.delete');

// Meta's Embedded Signup for a number that stays in the WhatsApp Business app («يخدم في الزوز»).
Route::get('/here/{token}', [LocationController::class, 'page'])->where('token', '[A-Za-z0-9]{48}')->middleware('throttle:30,1');
Route::get('/whatsapp/connect', [WhatsAppController::class, 'connectPage'])->name('whatsapp.connect')->middleware('throttle:20,1');

Route::prefix('admin')->middleware(RequireAdminHttps::class)->group(function () {
    Route::get('/auth/csrf', [AdminSessionController::class, 'csrf'])->middleware('throttle:60,1');
    Route::post('/auth/login', [AdminSessionController::class, 'login'])->middleware('throttle:5,1');
    Route::post('/auth/google', [AdminSessionController::class, 'google'])->middleware('throttle:10,1');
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
        Route::get('/api/teaching/feedback', [AdminLiboFeedbackController::class, 'index']);
        Route::post('/api/teaching/feedback/{id}/review', [AdminLiboFeedbackController::class, 'review'])->whereNumber('id')->middleware('throttle:120,1,libo-review');
        Route::get('/api/teaching/feedback/export', [AdminLiboFeedbackController::class, 'export'])->middleware('throttle:10,1,libo-export');
        Route::get('/api/speech/pronunciations', [AdminPronunciationController::class, 'index']);
        Route::post('/api/speech/pronunciations', [AdminPronunciationController::class, 'store'])->middleware('throttle:60,1');
        Route::put('/api/speech/pronunciations/{id}', [AdminPronunciationController::class, 'update'])->whereNumber('id')->middleware('throttle:60,1');
        Route::delete('/api/speech/pronunciations/{id}', [AdminPronunciationController::class, 'destroy'])->whereNumber('id')->middleware('throttle:60,1');
        Route::post('/api/speech/preview', [AdminPronunciationController::class, 'preview'])->middleware('throttle:10,1');
        Route::get('/api/dictation/words', [AdminDictationWordsController::class, 'index']);
        Route::post('/api/dictation/words', [AdminDictationWordsController::class, 'store'])->middleware('throttle:60,1');
        Route::put('/api/dictation/words/{id}', [AdminDictationWordsController::class, 'update'])->whereNumber('id')->middleware('throttle:60,1');
        Route::delete('/api/dictation/words/{id}', [AdminDictationWordsController::class, 'destroy'])->whereNumber('id')->middleware('throttle:60,1');
        Route::get('/api/teaching/samples', [AdminTeachingController::class, 'samples']);
        Route::put('/api/teaching/samples/{id}', [AdminTeachingController::class, 'updateSample'])->whereNumber('id')->middleware('throttle:30,1');
        Route::get('/api/billing/plans', [AdminBillingController::class, 'plans']);
        Route::post('/api/billing/plans', [AdminBillingController::class, 'storePlan']);
        Route::put('/api/billing/plans/{id}', [AdminBillingController::class, 'updatePlan'])->whereNumber('id');
        Route::get('/api/billing/exchange-rate', [AdminBillingController::class, 'exchangeRate']);
        Route::put('/api/billing/exchange-rate', [AdminBillingController::class, 'updateExchangeRate'])->middleware('throttle:20,1,billing-rate');
        Route::post('/api/billing/exchange-rate/refresh', [AdminBillingController::class, 'refreshExchangeRate'])->middleware('throttle:6,1,billing-rate-refresh');
        Route::put('/api/billing/exchange-rate/settings', [AdminBillingController::class, 'updateRateSettings'])->middleware('throttle:20,1,billing-rate');
        Route::get('/api/billing/cards', [AdminBillingController::class, 'cards']);
        Route::post('/api/billing/cards', [AdminBillingController::class, 'generateCards'])->middleware('throttle:10,1,billing-cards');
        Route::post('/api/billing/grants', [AdminBillingController::class, 'grant']);
    });
});

// Owner console pages (users, conversations, activity, sales, settings).
Route::prefix('admin/api/console')->middleware([RequireAdminHttps::class, EnsureAdminSession::class, AuthenticateSession::class, 'throttle:120,1'])->group(function () {
    Route::get('/overview', OverviewController::class);
    Route::get('/spend', SpendController::class);
    Route::get('/users', [UsersController::class, 'index']);
    Route::get('/users/{id}', [UsersController::class, 'show'])->whereNumber('id');
    Route::post('/users/{id}/suspend', [UsersController::class, 'suspend'])->whereNumber('id');
    Route::post('/users/{id}/unsuspend', [UsersController::class, 'unsuspend'])->whereNumber('id');
    Route::post('/users/{id}/verify-email', [UsersController::class, 'verifyEmail'])->whereNumber('id');
    Route::post('/users/{id}/revoke-sessions', [UsersController::class, 'revokeSessions'])->whereNumber('id');
    Route::post('/users/{id}/password-reset', [UsersController::class, 'sendPasswordReset'])->whereNumber('id')->middleware('throttle:5,1,console-reset');
    Route::post('/users/{id}/units', [UsersController::class, 'adjustUnits'])->whereNumber('id')->middleware('throttle:30,1,console-units');
    Route::post('/users/{id}/subscriptions/{subscription}/cancel', [UsersController::class, 'cancelSubscription'])->whereNumber(['id', 'subscription']);
    Route::get('/conversations', [ConversationsController::class, 'index']);
    Route::get('/conversations/{id}', [ConversationsController::class, 'show'])->whereNumber('id');
    Route::get('/activity/requests', [ActivityController::class, 'requests']);
    Route::get('/activity/audit', [ActivityController::class, 'auditLog']);
    Route::get('/sales/subscriptions', [SalesController::class, 'subscriptions']);
    Route::get('/sales/cards', [SalesController::class, 'cards']);
    Route::post('/sales/cards/{id}/void', [SalesController::class, 'voidCard'])->whereNumber('id');
    Route::post('/sales/batches/void', [SalesController::class, 'voidBatch'])->middleware('throttle:10,1,console-void-batch');
    Route::get('/lypay', [LypayController::class, 'index']);
    Route::get('/lypay/settings', [LypayController::class, 'settings']);
    Route::put('/lypay/settings', [LypayController::class, 'saveSettings'])->middleware('throttle:10,1,console-lypay-settings');
    Route::get('/lypay/{id}/receipt', [LypayController::class, 'receipt'])->whereNumber('id');
    Route::post('/lypay/{id}/approve', [LypayController::class, 'approve'])->whereNumber('id');
    Route::post('/lypay/{id}/reject', [LypayController::class, 'reject'])->whereNumber('id');
    Route::get('/errors', [ErrorsController::class, 'index']);
    Route::put('/errors/{id}', [ErrorsController::class, 'update'])->whereNumber('id');
    Route::get('/unmet', [UnmetRequestsController::class, 'index']);
    Route::post('/unmet/solve', [UnmetRequestsController::class, 'solve'])->middleware('throttle:20,1,console-unmet');
    Route::post('/unmet/dismiss', [UnmetRequestsController::class, 'dismiss']);
    Route::post('/unmet/reopen', [UnmetRequestsController::class, 'reopen']);
    Route::get('/reports', [SafetyReportsController::class, 'index']);
    Route::get('/reports/events', [SafetyReportsController::class, 'events']);
    Route::post('/reports/{id}', [SafetyReportsController::class, 'resolve'])->whereNumber('id');
    Route::get('/system', [SystemController::class, 'show']);
    Route::put('/account/profile', [SystemController::class, 'updateProfile'])->middleware('throttle:10,1,console-profile');
    Route::put('/account/password', [SystemController::class, 'changePassword'])->middleware('throttle:5,1,console-password');
});

// «صور نانو ليبو»: many pictures in a row from the phone, so a higher limit than the pages above.
Route::prefix('admin/api/console/nano-libo')->middleware([RequireAdminHttps::class, EnsureAdminSession::class, AuthenticateSession::class, 'throttle:600,1,console-nano-libo'])->group(function () {
    Route::get('/photos', [NanoLiboController::class, 'index']);
    Route::post('/photos', [NanoLiboController::class, 'store']);
    Route::get('/photos/{id}', [NanoLiboController::class, 'photo'])->whereNumber('id');
    Route::delete('/photos/{id}', [NanoLiboController::class, 'destroy'])->whereNumber('id');
    // «تدريب نانو ليبو»: pictures customers agreed to share, training, and the blind choice.
    Route::get('/samples', [NanoLiboTrainingController::class, 'samples']);
    Route::post('/samples/review', [NanoLiboTrainingController::class, 'review']);
    Route::get('/samples/{id}/picture', [NanoLiboTrainingController::class, 'sample'])->whereNumber('id');
    Route::get('/training', [NanoLiboTrainingController::class, 'training']);
    Route::post('/training', [NanoLiboTrainingController::class, 'start'])->middleware('throttle:10,1,console-nano-libo-train');
    Route::get('/versions/{id}', [NanoLiboTrainingController::class, 'version'])->whereNumber('id');
    Route::post('/versions/{id}/compare', [NanoLiboTrainingController::class, 'compare'])->whereNumber('id')->middleware('throttle:10,1,console-nano-libo-train');
    Route::post('/versions/{id}/choose', [NanoLiboTrainingController::class, 'choose'])->whereNumber('id');
    Route::get('/versions/{id}/pictures/{pair}/{side}', [NanoLiboTrainingController::class, 'versionPicture'])->whereNumber(['id', 'pair'])->where('side', 'a|b');
});
