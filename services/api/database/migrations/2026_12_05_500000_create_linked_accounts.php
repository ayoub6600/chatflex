<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // A customer's account in one of our own apps (Otlop, Taxista, GoalMaster, FaceCar), linked to ChatFlex.
        Schema::create('linked_accounts', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('app', 24);
            $table->string('partner_user_id', 64)->nullable();
            $table->string('name', 120)->nullable();
            $table->text('token');
            $table->timestamp('linked_at');
            $table->timestamp('revoked_at')->nullable();
            $table->timestamps();
            $table->index(['user_id', 'app']);
        });
        // An offer from a linked app, waiting for the customer's "confirm" tap in ChatFlex.
        Schema::create('link_quotes', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('app', 24);
            $table->string('partner_quote_id', 64);
            $table->json('quote');
            $table->string('status', 16)->default('open');
            $table->string('order_id', 64)->nullable();
            $table->uuid('idempotency_key');
            $table->timestamp('expires_at')->nullable();
            $table->timestamps();
            $table->index(['user_id', 'status']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('link_quotes');
        Schema::dropIfExists('linked_accounts');
    }
};
