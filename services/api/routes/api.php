<?php

use App\Http\Controllers\Api\V1\AuthController;
use App\Http\Controllers\Api\V1\ConversationController;
use App\Http\Controllers\Api\V1\DemoInvoiceController;
use App\Http\Controllers\Api\V1\DemoQuoteController;
use App\Http\Controllers\Api\V1\HealthController;
use App\Http\Controllers\Api\V1\ModelCatalogController;
use App\Http\Controllers\Api\V1\UsageController;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Route;

Route::prefix('v1')->group(function (): void {
    Route::get('/app/update-policy', function (Request $request) {
        $data = $request->validate(['platform' => ['required', 'in:android,ios,macos,windows']]);
        $policy = config('chatflex.updates.'.$data['platform']);

        return response()->json(['data' => ['min_build' => max(0, (int) $policy['min_build']), 'url' => $policy['url']]])
            ->header('Cache-Control', 'no-store');
    })->middleware('throttle:60,1');
    Route::get('/health', HealthController::class);
    Route::get('/models', ModelCatalogController::class);
    Route::post('/auth/register', [AuthController::class, 'register'])->middleware('throttle:5,1');
    Route::post('/auth/login', [AuthController::class, 'login'])->middleware('throttle:5,1');
    Route::middleware('auth:sanctum')->group(function (): void {
        Route::get('/usage', UsageController::class)->middleware('throttle:60,1');
        Route::get('/auth/me', [AuthController::class, 'me']);
        Route::post('/auth/logout', [AuthController::class, 'logout']);
        Route::get('/conversations', [ConversationController::class, 'index']);
        Route::post('/conversations', [ConversationController::class, 'store']);
        Route::get('/conversations/{id}', [ConversationController::class, 'show'])->whereNumber('id');
        Route::post('/conversations/{id}/messages', [ConversationController::class, 'message'])->whereNumber('id')->middleware('throttle:30,1');
    });
    Route::post('/demo/quotes', DemoQuoteController::class)->middleware('throttle:30,1');
    Route::post('/demo/invoices', [DemoInvoiceController::class, 'store'])->middleware('throttle:30,1');
    Route::get('/demo/invoices', [DemoInvoiceController::class, 'index'])->middleware('throttle:30,1');
});
