<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Every dinar reading seen in a Telegram post, applied or not (cash or bank cheque).
        Schema::create('lyd_rate_ticks', function (Blueprint $table) {
            $table->id();
            $table->string('kind', 8);
            $table->unsignedInteger('rate_milli');
            $table->timestamp('posted_at');
            $table->string('channel', 64);
            $table->unsignedBigInteger('post_id');
            $table->timestamp('created_at');
            $table->unique(['kind', 'posted_at', 'channel']);
            $table->index(['kind', 'posted_at']);
        });
        Schema::table('exchange_rates', function (Blueprint $table) {
            $table->unsignedInteger('market_milli')->nullable();
            $table->unsignedInteger('margin_milli')->default(0);
            $table->string('source_ref', 80)->nullable();
            $table->timestamp('posted_at')->nullable();
        });
        DB::table('exchange_rates')->update(['market_milli' => DB::raw('rate_milli')]);
        Schema::create('pricing_settings', function (Blueprint $table) {
            $table->id();
            $table->unsignedInteger('margin_milli')->default(0);
            $table->string('telegram_channels', 200)->nullable();
            $table->timestamp('feed_checked_at')->nullable();
            $table->timestamps();
        });
        DB::table('pricing_settings')->insert(['id' => 1, 'margin_milli' => 0, 'created_at' => now(), 'updated_at' => now()]);
    }

    public function down(): void
    {
        Schema::dropIfExists('pricing_settings');
        Schema::table('exchange_rates', function (Blueprint $table) {
            $table->dropColumn(['market_milli', 'margin_milli', 'source_ref', 'posted_at']);
        });
        Schema::dropIfExists('lyd_rate_ticks');
    }
};
