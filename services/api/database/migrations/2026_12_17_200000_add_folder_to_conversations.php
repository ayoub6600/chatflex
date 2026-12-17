<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Customers sort their chats into folders («الشغل»، «الدراسة»…). A folder is
        // just a short name on the chat: no folder table, empty folders don't exist.
        Schema::table('conversations', function (Blueprint $table) {
            $table->string('folder', 40)->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('conversations', function (Blueprint $table) {
            $table->dropColumn('folder');
        });
    }
};
