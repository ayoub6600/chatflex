<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // What each paid AI service cost us per day, so the owner knows when to top up.
        Schema::create('ai_spend_daily', function (Blueprint $table) {
            $table->id();
            $table->date('day');
            $table->string('provider', 32);
            $table->string('model', 96);
            $table->unsignedInteger('requests')->default(0);
            $table->unsignedBigInteger('input_tokens')->default(0);
            $table->unsignedBigInteger('cached_tokens')->default(0);
            $table->unsignedBigInteger('output_tokens')->default(0);
            $table->unsignedInteger('images')->default(0);
            // Millionths of a US dollar.
            $table->unsignedBigInteger('cost_micros')->default(0);
            $table->unique(['day', 'provider', 'model']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('ai_spend_daily');
    }
};
