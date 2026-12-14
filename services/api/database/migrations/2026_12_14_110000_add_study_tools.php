<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // «محاكي امتحان الشهادة»: a full timed exam, marked out of 100.
        Schema::table('study_quizzes', function (Blueprint $table) {
            $table->string('mode', 10)->default('practice');
            $table->unsignedInteger('time_limit')->nullable();
        });
        // «الحفظ الذكي»: flash cards that come back just before they are forgotten (Leitner boxes).
        Schema::create('study_cards', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->foreignId('note_id')->nullable()->constrained('study_notes')->cascadeOnDelete();
            $table->string('subject', 20);
            $table->string('question', 300);
            $table->string('answer', 400);
            $table->unsignedTinyInteger('box')->default(0);
            $table->timestamp('due_at');
            $table->unsignedInteger('reviews')->default(0);
            $table->timestamps();
            $table->index(['user_id', 'due_at']);
        });
        // «صحّحلي ورقتي»: a photo of the student's own written answer, marked step by step.
        Schema::create('study_reviews', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('subject', 20);
            $table->text('read_text');
            $table->json('result');
            $table->timestamps();
            $table->index(['user_id', 'id']);
        });
        // «خطة المذاكرة»: a day-by-day plan up to the exam, with a daily reminder.
        Schema::create('study_plans', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->unique()->constrained()->cascadeOnDelete();
            $table->date('exam_date');
            $table->json('subjects');
            $table->json('days');
            $table->unsignedTinyInteger('remind_hour')->default(18);
            $table->date('reminded_on')->nullable();
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('study_plans');
        Schema::dropIfExists('study_reviews');
        Schema::dropIfExists('study_cards');
        Schema::table('study_quizzes', function (Blueprint $table) {
            $table->dropColumn(['mode', 'time_limit']);
        });
    }
};
