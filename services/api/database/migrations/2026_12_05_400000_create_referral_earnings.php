<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // The inviter's share of each payment a friend makes in their first months.
        Schema::create('referral_earnings', function (Blueprint $table) {
            $table->id();
            $table->foreignId('referral_id')->constrained('referrals')->cascadeOnDelete();
            $table->foreignId('referrer_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('referred_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('subscription_id')->unique()->constrained('subscriptions')->cascadeOnDelete();
            $table->unsignedInteger('payment_minor');
            $table->unsignedInteger('amount_minor');
            $table->unsignedSmallInteger('percent_bp');
            $table->string('currency', 3)->default('LYD');
            $table->string('status', 16)->default('pending');
            $table->timestamp('paid_at')->nullable();
            $table->timestamps();
            $table->index(['referrer_id', 'status']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('referral_earnings');
    }
};
