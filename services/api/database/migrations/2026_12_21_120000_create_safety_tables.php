<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Content safety (App Store guideline 1.2): what the filters refused, what customers reported,
 * and who blocked whom.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('safety_events', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->nullable()->constrained()->nullOnDelete();
            $table->string('where', 30); // input, photo, draw_prompt, picture, reply, guest, nickname, auto
            $table->string('category', 30);
            $table->string('excerpt', 500)->nullable();
            $table->timestamp('created_at')->nullable();
            $table->index(['user_id', 'created_at']);
        });

        Schema::create('content_reports', function (Blueprint $table) {
            $table->id();
            $table->foreignId('reporter_id')->constrained('users')->cascadeOnDelete();
            $table->string('kind', 20); // message (an AI reply or picture), player (a nickname on the leaderboard)
            $table->unsignedBigInteger('message_id')->nullable();
            $table->foreignId('reported_user_id')->nullable()->constrained('users')->nullOnDelete();
            $table->string('reason', 30);
            $table->string('note', 500)->nullable();
            $table->text('snapshot')->nullable(); // what the reporter saw, kept even if the content is removed
            $table->string('status', 20)->default('open'); // open, removed, dismissed, suspended
            $table->timestamp('resolved_at')->nullable();
            $table->timestamps();
            $table->index(['status', 'created_at']);
        });

        Schema::create('user_blocks', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->foreignId('blocked_user_id')->constrained('users')->cascadeOnDelete();
            $table->timestamp('created_at')->nullable();
            $table->unique(['user_id', 'blocked_user_id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('user_blocks');
        Schema::dropIfExists('content_reports');
        Schema::dropIfExists('safety_events');
    }
};
