<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // What kind of call it is (chat, drive or the interpreter's language), so a call that reconnects
        // after Google's 10-minute limit gets the same octopus back; and how many times it reconnected.
        Schema::table('live_sessions', function (Blueprint $table) {
            $table->string('mode', 12)->default('chat')->after('voice');
            $table->string('translate', 8)->nullable()->after('mode');
            $table->unsignedSmallInteger('resumes')->default(0)->after('translate');
        });
    }

    public function down(): void
    {
        Schema::table('live_sessions', function (Blueprint $table) {
            $table->dropColumn(['mode', 'translate', 'resumes']);
        });
    }
};
