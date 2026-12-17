<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // «طلبات ما تنفذتش»: what customers asked for that the assistant could not do, so the owner can
        // teach it the best way and have it come back to each customer with a real answer.
        Schema::create('unmet_requests', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->nullable()->constrained()->nullOnDelete();
            $table->foreignId('conversation_id')->nullable()->constrained()->nullOnDelete();
            $table->unsignedBigInteger('user_message_id')->nullable();
            $table->unsignedBigInteger('assistant_message_id')->nullable();
            // The customer's words, and the assistant's short note on what it was missing.
            $table->string('request', 1000);
            $table->string('category', 80);
            $table->string('category_key', 80)->index();
            $table->string('need', 300)->nullable();
            // open → solved (owner taught it) | dismissed (won't do); retried when it came back to the customer.
            $table->string('status', 12)->default('open')->index();
            $table->unsignedBigInteger('lesson_id')->nullable();
            $table->string('retry_status', 12)->nullable();
            $table->unsignedBigInteger('retry_message_id')->nullable();
            $table->timestamp('retried_at')->nullable();
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('unmet_requests');
    }
};
