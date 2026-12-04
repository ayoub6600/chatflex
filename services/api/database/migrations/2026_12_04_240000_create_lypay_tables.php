<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Buying a plan by bank transfer (LYPay), as in Otlop: the customer transfers from their bank app,
 * uploads the receipt screenshot, and the owner approves (the plan is granted once) or rejects with
 * a reason. open_user_id makes "one open request per customer" a database rule.
 *
 *   sent -> approved | rejected
 */
return new class extends Migration
{
    public function up(): void
    {
        if (! Schema::hasTable('lypay_settings')) {
            Schema::create('lypay_settings', function (Blueprint $table) {
                $table->id();
                $table->boolean('enabled')->default(false);
                $table->string('bank_name', 80)->nullable();
                $table->string('account_name', 120)->nullable();
                $table->string('account_number', 60)->nullable();
                $table->string('iban', 60)->nullable();
                $table->string('note', 300)->nullable();
                $table->timestamps();
            });
        }
        if (! Schema::hasTable('lypay_requests')) {
            Schema::create('lypay_requests', function (Blueprint $table) {
                $table->id();
                $table->string('reference', 12)->unique();
                $table->foreignId('user_id')->constrained()->cascadeOnDelete();
                $table->unsignedBigInteger('open_user_id')->nullable()->unique();
                $table->foreignId('plan_id')->constrained('plans');
                $table->unsignedInteger('amount_minor');
                $table->string('receipt_path', 190);
                $table->string('receipt_mime', 40);
                $table->char('receipt_hash', 64)->index();
                $table->unsignedBigInteger('duplicate_of')->nullable();
                $table->string('status', 12)->default('sent')->index();
                $table->string('reject_reason', 200)->nullable();
                $table->foreignId('reviewed_by')->nullable()->constrained('users')->nullOnDelete();
                $table->timestamp('reviewed_at')->nullable();
                $table->unsignedBigInteger('subscription_id')->nullable();
                $table->timestamps();
            });
        }
    }

    public function down(): void
    {
        Schema::dropIfExists('lypay_requests');
        Schema::dropIfExists('lypay_settings');
    }
};
