<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('plans', function (Blueprint $table) {
            $table->id();
            $table->string('code', 40)->unique();
            $table->string('name_ar', 80);
            $table->string('name_en', 80);
            $table->unsignedInteger('price_minor');
            $table->char('currency', 3)->default('LYD');
            $table->unsignedSmallInteger('period_days');
            $table->unsignedInteger('message_units');
            $table->boolean('active')->default(false);
            $table->timestamps();
        });
        Schema::create('subscriptions', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->foreignId('plan_id')->constrained()->restrictOnDelete();
            $table->timestamp('starts_at');
            $table->timestamp('ends_at');
            $table->unsignedInteger('units_granted');
            $table->unsignedInteger('units_remaining');
            $table->unsignedInteger('price_minor');
            $table->char('currency', 3);
            $table->string('source', 16);
            $table->string('source_ref', 80)->nullable();
            $table->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
            $table->index(['user_id', 'ends_at']);
        });
        Schema::create('ledger_entries', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->foreignId('subscription_id')->nullable()->constrained()->nullOnDelete();
            $table->string('kind', 16);
            $table->integer('units');
            $table->string('reason', 120);
            $table->foreignId('conversation_request_id')->nullable()->constrained('conversation_requests')->nullOnDelete();
            $table->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('created_at');
            $table->unique(['conversation_request_id', 'kind']);
            $table->index(['user_id', 'id']);
        });
        Schema::create('recharge_cards', function (Blueprint $table) {
            $table->id();
            $table->foreignId('plan_id')->constrained()->restrictOnDelete();
            $table->string('batch', 40);
            $table->char('code_hash', 64)->unique();
            $table->char('code_last4', 4);
            $table->string('status', 16)->default('unused');
            $table->foreignId('redeemed_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('redeemed_at')->nullable();
            $table->foreignId('subscription_id')->nullable()->constrained()->nullOnDelete();
            $table->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
            $table->index(['batch', 'id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('recharge_cards');
        Schema::dropIfExists('ledger_entries');
        Schema::dropIfExists('subscriptions');
        Schema::dropIfExists('plans');
    }
};
