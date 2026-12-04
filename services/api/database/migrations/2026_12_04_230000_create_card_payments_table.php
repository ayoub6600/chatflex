<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('card_payments')) {
            return;
        }
        Schema::create('card_payments', function (Blueprint $table) {
            $table->uuid('id')->primary();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->foreignId('plan_id')->constrained('plans');
            $table->string('gateway', 20)->default('moamalat');
            $table->string('merchant_reference', 20)->unique();
            $table->unsignedInteger('amount_minor');
            $table->string('currency', 3)->default('LYD');
            $table->string('status', 20)->default('pending')->index();
            $table->string('gateway_status', 20)->nullable();
            $table->string('gateway_transaction_id', 64)->nullable();
            $table->string('failure_reason', 40)->nullable();
            $table->string('last_check_result', 255)->nullable();
            $table->timestamp('callback_received_at')->nullable();
            $table->text('callback_payload')->nullable();
            $table->timestamp('gateway_checked_at')->nullable();
            $table->unsignedInteger('gateway_check_count')->default(0);
            $table->timestamp('next_check_at')->nullable()->index();
            $table->unsignedBigInteger('subscription_id')->nullable();
            $table->timestamp('paid_at')->nullable();
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('card_payments');
    }
};
