<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('owner_style_samples', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->foreignId('message_id')->nullable()->constrained('messages')->nullOnDelete();
            $table->text('text');
            $table->string('mood', 16)->default('neutral');
            $table->boolean('active')->default(true);
            $table->timestamps();
            $table->index(['active', 'id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('owner_style_samples');
    }
};
