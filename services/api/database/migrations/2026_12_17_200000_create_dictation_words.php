<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Voice typing dictionary: what the engine writes wrong («heard») and how it is written
        // («written»). A row without «heard» is just a word the engine should know (a name, a place).
        // Customers' own fixes arrive inactive; the owner switches the good ones on.
        Schema::create('dictation_words', function (Blueprint $table) {
            $table->id();
            $table->string('heard', 120)->nullable();
            $table->string('written', 120);
            $table->boolean('active')->default(true);
            $table->string('source', 16)->default('owner');
            $table->unsignedInteger('times')->default(1);
            $table->foreignId('user_id')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
            $table->unique(['heard', 'written']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('dictation_words');
    }
};
