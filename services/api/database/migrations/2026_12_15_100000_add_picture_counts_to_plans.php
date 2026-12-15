<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Each tier has its own number of pictures to draw, like its voice minutes.
        Schema::table('plans', function (Blueprint $table) {
            $table->unsignedInteger('image_count')->default(0);
        });
        Schema::table('subscriptions', function (Blueprint $table) {
            $table->unsignedInteger('images_granted')->default(0);
            $table->unsignedInteger('images_remaining')->default(0);
        });
        // A starting number the owner can change: one picture for every 20 messages.
        DB::table('plans')->update(['image_count' => DB::raw('message_units / 20')]);
        DB::table('subscriptions')->where('ends_at', '>', now())->update([
            'images_granted' => DB::raw('units_granted / 20'), 'images_remaining' => DB::raw('units_granted / 20'),
        ]);
    }

    public function down(): void
    {
        Schema::table('subscriptions', function (Blueprint $table) {
            $table->dropColumn(['images_granted', 'images_remaining']);
        });
        Schema::table('plans', function (Blueprint $table) {
            $table->dropColumn('image_count');
        });
    }
};
