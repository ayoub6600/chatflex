<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // A photo the customer sent with a message, kept privately on the server disk.
        Schema::table('messages', function (Blueprint $table) {
            $table->string('image_path', 190)->nullable();
            $table->string('image_mime', 40)->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('messages', function (Blueprint $table) {
            $table->dropColumn(['image_path', 'image_mime']);
        });
    }
};
