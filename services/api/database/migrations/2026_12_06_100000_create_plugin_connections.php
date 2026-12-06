<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // A customer's Google or Canva account connected to ChatFlex (OAuth tokens, encrypted).
        Schema::create('plugin_connections', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('plugin', 24);
            $table->string('account', 190)->nullable();
            $table->text('access_token');
            $table->text('refresh_token')->nullable();
            $table->timestamp('expires_at')->nullable();
            $table->timestamps();
            $table->unique(['user_id', 'plugin']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('plugin_connections');
    }
};
