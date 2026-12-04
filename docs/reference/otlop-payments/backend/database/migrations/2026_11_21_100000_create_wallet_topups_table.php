<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * One row per bank-card (Moamalat) wallet top-up attempt. The wallet is credited only by the server, only once, and only
 * after the gateway's own record (FilterTransactions) shows an approved sale for exactly this reference, amount and
 * currency (see App\Services\Payment\MoamalatTopUpService::verify). Additive; nothing existing changes.
 *
 * Admin can query: status IN ('needs_review') = paid at the bank but not credited automatically (amount/currency
 * mismatch, reversed, or the page said success and the bank never listed it) — a person decides.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('wallet_topups', function (Blueprint $table) {
            $table->uuid('id')->primary();
            $table->unsignedBigInteger('user_id')->index();
            $table->string('gateway', 20)->default('moamalat');
            $table->string('merchant_reference', 64)->unique();
            $table->decimal('amount', 12, 3);
            $table->unsignedBigInteger('amount_minor');
            $table->string('currency', 8);
            // pending | paid | failed | cancelled | needs_review
            $table->string('status', 20)->default('pending')->index();
            $table->string('failure_reason', 120)->nullable();

            // what the gateway itself says (FilterTransactions)
            $table->string('gateway_status', 20)->nullable();
            $table->string('gateway_transaction_id', 40)->nullable();
            $table->timestamp('gateway_checked_at')->nullable();
            $table->unsignedInteger('gateway_check_count')->default(0);
            $table->timestamp('next_check_at')->nullable()->index();
            $table->string('last_check_result', 255)->nullable();

            // what the checkout page relayed (sanitised: masked account, no token values) — evidence only, never credits
            $table->timestamp('callback_received_at')->nullable();
            $table->text('callback_payload')->nullable();
            $table->boolean('callback_signature_ok')->nullable();

            // the one credit
            $table->string('verified_by', 30)->nullable();
            $table->string('wallet_transaction_id', 64)->nullable()->unique();
            $table->timestamp('credited_at')->nullable();
            $table->timestamp('customer_notified_at')->nullable();

            // a person's decision on a needs_review case (Admin)
            $table->string('resolution', 30)->nullable();
            $table->string('resolved_by', 80)->nullable();
            $table->timestamp('resolved_at')->nullable();
            $table->string('resolution_note', 500)->nullable();

            $table->timestamps();
            $table->index(['user_id', 'created_at']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('wallet_topups');
    }
};
