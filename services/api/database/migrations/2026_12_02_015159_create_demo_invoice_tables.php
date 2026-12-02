<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Run the migrations.
     */
    public function up(): void
    {
        Schema::create('demo_wallets', function (Blueprint $table) {
            $table->id();
            $table->unsignedInteger('balance');
            $table->timestamps();
        });
        Schema::create('demo_invoice_operations', function (Blueprint $table) {
            $table->id();
            $table->uuid('request_key')->unique();
            $table->string('image_hash', 64);
            $table->string('prompt_hash', 64);
            $table->unsignedInteger('units');
            $table->unsignedInteger('balance_after');
            $table->timestamps();
        });
    }

    /**
     * Reverse the migrations.
     */
    public function down(): void
    {
        Schema::dropIfExists('demo_invoice_operations');
        Schema::dropIfExists('demo_wallets');
    }
};
