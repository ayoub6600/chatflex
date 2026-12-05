<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // One Gemini Live voice call: who, how long, and what both sides said (for owner review and learning).
        Schema::create('live_sessions', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('model', 80);
            $table->string('voice', 40);
            $table->string('status', 12)->default('started');
            $table->unsignedInteger('max_seconds');
            $table->unsignedInteger('seconds')->nullable();
            $table->json('transcript')->nullable();
            $table->json('usage')->nullable();
            $table->timestamp('ended_at')->nullable();
            $table->timestamps();
            $table->index(['user_id', 'created_at']);
            $table->index('created_at');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('live_sessions');
    }
};
