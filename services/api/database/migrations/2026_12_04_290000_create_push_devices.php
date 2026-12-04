<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Phones that accepted notifications (Apple push tokens), one row per phone.
        Schema::create('push_devices', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('token', 200)->unique();
            $table->string('platform', 12)->default('ios');
            $table->string('environment', 12)->default('production');
            $table->string('locale', 8)->default('ar');
            $table->timestamp('last_seen_at')->nullable();
            $table->timestamps();
            $table->index('user_id');
        });
        Schema::table('subscriptions', function (Blueprint $table) {
            $table->timestamp('expiry_reminded_at')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('subscriptions', function (Blueprint $table) {
            $table->dropColumn('expiry_reminded_at');
        });
        Schema::dropIfExists('push_devices');
    }
};
