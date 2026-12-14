<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // «وريني» shows a shop's products with prices only when the merchant chose to be listed.
        Schema::table('shop_profiles', function (Blueprint $table) {
            $table->boolean('listed')->default(false)->after('auto_reply');
        });
        // The snake game played while a picture is drawn: each player's best score per week.
        Schema::create('snake_scores', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('week', 8);
            $table->unsignedSmallInteger('best');
            $table->timestamp('rewarded_at')->nullable();
            $table->timestamps();
            $table->unique(['week', 'user_id']);
            $table->index(['week', 'best']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('snake_scores');
        Schema::table('shop_profiles', function (Blueprint $table) {
            $table->dropColumn('listed');
        });
    }
};
