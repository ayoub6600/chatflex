<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('speech_pronunciations', function (Blueprint $table) {
            $table->id();
            // What appears in a written reply, e.g. "شن".
            $table->string('phrase', 120)->unique();
            // How the voice should say it, with tashkeel or Libyan spelling, e.g. "شِنْ".
            $table->string('spoken', 240);
            $table->boolean('active')->default(true);
            $table->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $table->foreignId('updated_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('speech_pronunciations');
    }
};
