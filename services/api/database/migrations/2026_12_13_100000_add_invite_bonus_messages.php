<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Extra free messages earned by inviting friends, used after the free daily quota runs out. They never expire.
        Schema::table('users', function (Blueprint $table) {
            $table->unsignedInteger('bonus_messages')->default(0);
        });
        // The friend's welcome gift is given on joining; the inviter's gift once the friend really chats.
        Schema::table('referrals', function (Blueprint $table) {
            $table->unsignedInteger('friend_bonus')->default(0);
            $table->unsignedInteger('inviter_bonus')->default(0);
            $table->timestamp('activated_at')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('referrals', function (Blueprint $table) {
            $table->dropColumn(['friend_bonus', 'inviter_bonus', 'activated_at']);
        });
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn('bonus_messages');
        });
    }
};
