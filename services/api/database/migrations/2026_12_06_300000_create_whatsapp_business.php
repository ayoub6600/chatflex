<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // A merchant's own number, hosted as a phone number on ChatFlex's WhatsApp Business account
        // (our verified portfolio and our Meta billing); pending until the merchant enters Meta's code.
        Schema::create('whatsapp_accounts', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->unique()->constrained('users')->cascadeOnDelete();
            $table->string('waba_id', 40);
            $table->string('phone_number_id', 40)->unique();
            $table->string('status', 16)->default('pending'); // pending | active
            $table->string('display_phone', 40)->nullable();
            $table->string('name', 190)->nullable();
            $table->timestamps();
        });

        // Messages between the merchant's number and their customers (wa_id = the customer's number).
        Schema::create('whatsapp_messages', function (Blueprint $table) {
            $table->id();
            $table->foreignId('whatsapp_account_id')->constrained('whatsapp_accounts')->cascadeOnDelete();
            $table->string('wa_id', 32);
            $table->string('contact_name', 190)->nullable();
            $table->string('direction', 3); // in | out
            $table->string('type', 16);
            $table->text('body')->nullable();
            $table->string('media_id', 64)->nullable();
            $table->string('wamid', 128)->nullable()->unique();
            $table->string('status', 16)->nullable();
            $table->timestamps();
            $table->index(['whatsapp_account_id', 'wa_id', 'id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('whatsapp_messages');
        Schema::dropIfExists('whatsapp_accounts');
    }
};
