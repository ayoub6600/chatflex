<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // A customer's Windows computer running ChatFlex with «اسمح بالتحكم» on, and what it found there.
        Schema::create('desktop_agents', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('machine', 120);
            $table->json('found')->nullable();
            // Table and column names of the program's own database (read-only lookups), when it has one.
            $table->mediumText('schema')->nullable();
            $table->timestamp('seen_at')->nullable();
            $table->timestamps();
            $table->unique(['user_id', 'machine']);
        });
        // A job the assistant handed to that computer: «اعمل فاتورة مبدئية لـ… وابعثها على الواتساب».
        Schema::create('desktop_jobs', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('conversation_id')->nullable()->constrained('conversations')->nullOnDelete();
            $table->text('goal');
            $table->string('deliver', 190)->default('chat');
            $table->string('status', 16)->default('queued');
            $table->string('machine', 120)->nullable();
            $table->unsignedSmallInteger('steps')->default(0);
            $table->json('history')->nullable();
            $table->text('result')->nullable();
            $table->timestamps();
            $table->index(['user_id', 'status']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('desktop_jobs');
        Schema::dropIfExists('desktop_agents');
    }
};
