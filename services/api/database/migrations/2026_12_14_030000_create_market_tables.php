<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // «سوق اليوم»: world prices we fetch (gold per ounce in dollars), with history.
        Schema::create('market_quotes', function (Blueprint $table) {
            $table->id();
            $table->string('code', 24);
            $table->unsignedBigInteger('value_milli');
            $table->string('source', 40);
            $table->timestamp('created_at');
            $table->index(['code', 'id']);
        });
        // A customer's "tell me when …" alerts. One-shot: triggered_at is set when it fires.
        Schema::create('price_alerts', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('item', 16);
            $table->string('direction', 8);
            $table->unsignedBigInteger('threshold_milli');
            $table->timestamp('triggered_at')->nullable();
            $table->unsignedBigInteger('triggered_milli')->nullable();
            $table->timestamps();
            $table->index(['triggered_at', 'item']);
            $table->index(['user_id', 'id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('price_alerts');
        Schema::dropIfExists('market_quotes');
    }
};
