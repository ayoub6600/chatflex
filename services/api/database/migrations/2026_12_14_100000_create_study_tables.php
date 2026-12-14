<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // «لخّصلي الملزمة»: a summary made from photos of notes, a file or pasted text.
        Schema::create('study_notes', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('subject', 20);
            $table->string('grade', 10)->nullable();
            $table->string('title', 200);
            $table->longText('source_text');
            $table->json('summary');
            $table->timestamps();
            $table->index(['user_id', 'id']);
        });
        // «امتحان تجريبي»: questions with their right answers (kept here, sent only after submitting).
        Schema::create('study_quizzes', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->foreignId('note_id')->nullable()->constrained('study_notes')->nullOnDelete();
            $table->string('subject', 20);
            $table->string('grade', 10)->nullable();
            $table->string('topic', 300);
            $table->string('difficulty', 10);
            $table->json('questions');
            $table->json('answers')->nullable();
            $table->unsignedSmallInteger('score')->nullable();
            $table->unsignedSmallInteger('total');
            $table->unsignedInteger('seconds')->nullable();
            $table->timestamp('finished_at')->nullable();
            $table->timestamps();
            $table->index(['user_id', 'subject', 'id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('study_quizzes');
        Schema::dropIfExists('study_notes');
    }
};
