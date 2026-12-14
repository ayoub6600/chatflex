<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /** Replies written by the small model on the phone with no internet, synced later. */
    public function up(): void
    {
        Schema::table('messages', function (Blueprint $table) {
            $table->boolean('on_device')->default(false);
        });
    }

    public function down(): void
    {
        Schema::table('messages', fn (Blueprint $table) => $table->dropColumn('on_device'));
    }
};
