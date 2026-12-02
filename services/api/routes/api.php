<?php

use App\Http\Controllers\Api\V1\DemoInvoiceController;
use App\Http\Controllers\Api\V1\DemoQuoteController;
use App\Http\Controllers\Api\V1\HealthController;
use App\Http\Controllers\Api\V1\ModelCatalogController;
use Illuminate\Support\Facades\Route;

Route::prefix('v1')->group(function (): void {
    Route::get('/health', HealthController::class);
    Route::get('/models', ModelCatalogController::class);
    Route::post('/demo/quotes', DemoQuoteController::class)->middleware('throttle:30,1');
    Route::post('/demo/invoices', [DemoInvoiceController::class, 'store'])->middleware('throttle:30,1');
    Route::get('/demo/invoices', [DemoInvoiceController::class, 'index'])->middleware('throttle:30,1');
});
