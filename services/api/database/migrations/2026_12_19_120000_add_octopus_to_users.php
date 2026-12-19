<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // «أخطبوطي»: the customer's own octopus (name, colour, clothes, hat, glasses, style),
        // kept with the account so it looks the same on every phone and answers to its name.
        Schema::table('users', function (Blueprint $table) {
            $table->json('octopus')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn('octopus');
        });
    }
};
