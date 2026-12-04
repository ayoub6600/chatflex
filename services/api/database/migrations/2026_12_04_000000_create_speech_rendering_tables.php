<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Run the migrations.
     */
    public function up(): void
    {
        Schema::create('speech_budget_lock', function (Blueprint $table) {
            $table->unsignedTinyInteger('id')->primary();
        });
        DB::table('speech_budget_lock')->insert(['id' => 1]);
        Schema::create('speech_daily_attempts', function (Blueprint $table) {
            $table->date('day');
            $table->string('scope', 16);
            $table->unsignedBigInteger('scope_id');
            $table->unsignedInteger('attempts')->default(0);
            $table->primary(['day', 'scope', 'scope_id']);
        });
        Schema::create('speech_renders', function (Blueprint $table) {
            $table->id();
            $table->foreignId('message_id')->unique()->constrained()->cascadeOnDelete();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('profile', 64);
            $table->char('content_hash', 64);
            $table->string('status', 16);
            $table->unsignedTinyInteger('consent_version');
            $table->longText('audio_ciphertext')->nullable();
            $table->timestamp('expires_at')->index();
            $table->timestamps();
        });
    }

    /**
     * Reverse the migrations.
     */
    public function down(): void
    {
        Schema::dropIfExists('speech_renders');
        Schema::dropIfExists('speech_daily_attempts');
        Schema::dropIfExists('speech_budget_lock');
    }
};
