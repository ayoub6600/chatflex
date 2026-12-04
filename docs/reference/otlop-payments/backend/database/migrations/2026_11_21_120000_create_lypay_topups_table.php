<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * «شحن بتحويل LYPay»: the customer transfers to the company account from their own bank app (LYPay, the Central Bank of
 * Libya's instant transfer), uploads the screenshot, and an admin approves (wallet credited once, REAL money) or rejects
 * with a reason the customer reads. See App\Services\Payment\LypayTopUpService. Additive; nothing existing changes.
 *
 *   sent ── an admin opens it ──> checking ──> approved | rejected
 *
 * open_user_id is the customer's id while the request is open (sent|checking) and NULL once decided: the unique index
 * makes "one open request per customer" a database rule, not only a check in code.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('lypay_topups', function (Blueprint $table) {
            $table->id();
            $table->string('reference', 12)->unique();               // LP + 8 characters without look-alikes
            $table->unsignedBigInteger('user_id')->index();
            $table->unsignedBigInteger('open_user_id')->nullable()->unique();
            $table->string('currency', 8)->default('LYD');
            $table->decimal('amount_claimed', 12, 2);
            $table->decimal('amount_credited', 12, 2)->nullable();

            // what the app read from the screenshot on the phone (a hint for the admin, never trusted)
            $table->decimal('ocr_amount', 12, 2)->nullable();
            $table->string('ocr_reference', 60)->nullable();

            // the screenshot: private disk only, served to admins through the API, never a public URL
            $table->string('receipt_path', 190);
            $table->string('receipt_mime', 40)->default('image/jpeg');
            $table->char('receipt_hash', 64)->index();                // sha256 of the bytes the customer sent
            $table->unsignedBigInteger('duplicate_of')->nullable();   // an earlier request with the same picture (flagged, not refused)

            // sent | checking | approved | rejected
            $table->string('status', 12)->default('sent')->index();
            $table->string('reject_reason', 200)->nullable();
            $table->string('note', 500)->nullable();                  // the admin's own note on approval
            $table->string('reviewed_by', 120)->nullable();
            $table->timestamp('checking_at')->nullable();
            $table->timestamp('reviewed_at')->nullable();
            $table->timestamp('reminded_at')->nullable();

            // the one credit
            $table->string('wallet_transaction_id', 64)->nullable()->unique();

            $table->timestamps();
            $table->index(['status', 'created_at']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('lypay_topups');
    }
};
