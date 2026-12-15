<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // The student's public face in challenges and the honour board (opt-in, a nickname, never the real name).
        Schema::create('study_profiles', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->unique()->constrained()->cascadeOnDelete();
            $table->string('nickname', 24);
            $table->string('city', 40)->nullable();
            $table->string('school', 80)->nullable();
            $table->string('school_key', 80)->nullable();
            $table->string('parent_code', 12)->nullable()->unique();
            $table->timestamp('parent_code_expires_at')->nullable();
            $table->timestamps();
            $table->index(['city']);
            $table->index(['school_key']);
        });
        // «تحدّى صاحبك»: the same questions for everyone who joins with the code.
        Schema::create('study_challenges', function (Blueprint $table) {
            $table->id();
            $table->string('code', 12)->unique();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('subject', 20);
            $table->string('topic', 300);
            $table->json('questions');
            $table->timestamp('expires_at');
            $table->timestamps();
        });
        Schema::table('study_quizzes', function (Blueprint $table) {
            $table->foreignId('challenge_id')->nullable()->constrained('study_challenges')->nullOnDelete();
        });
        // «لوحة ولي الأمر»: a parent's account sees a child's study numbers, only after the child shared a code.
        Schema::create('study_guardians', function (Blueprint $table) {
            $table->id();
            $table->foreignId('guardian_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('student_id')->constrained('users')->cascadeOnDelete();
            $table->timestamp('weekly_sent_at')->nullable();
            $table->timestamps();
            $table->unique(['guardian_id', 'student_id']);
            $table->index('student_id');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('study_guardians');
        Schema::table('study_quizzes', function (Blueprint $table) {
            $table->dropConstrainedForeignId('challenge_id');
        });
        Schema::dropIfExists('study_challenges');
        Schema::dropIfExists('study_profiles');
    }
};
