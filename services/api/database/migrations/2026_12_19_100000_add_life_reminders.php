<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // «ذاكرة الحياة»: a memory can carry a reminder the octopus sends by itself at that time.
        Schema::table('user_memories', function (Blueprint $table) {
            $table->timestamp('remind_at')->nullable();
            // null = once; yearly = birthdays and anniversaries.
            $table->string('repeat', 8)->nullable();
            $table->timestamp('reminded_at')->nullable();
            $table->index(['remind_at', 'reminded_at']);
        });
    }

    public function down(): void
    {
        Schema::table('user_memories', function (Blueprint $table) {
            $table->dropIndex(['remind_at', 'reminded_at']);
            $table->dropColumn(['remind_at', 'repeat', 'reminded_at']);
        });
    }
};
