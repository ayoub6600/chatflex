<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // «بنك امتحانات الشهادة»: real past papers the owner adds from official or teacher copies,
        // checked by the owner before students see them. Never written by the AI.
        Schema::create('study_bank_papers', function (Blueprint $table) {
            $table->id();
            $table->string('subject', 20);
            $table->string('grade', 10);
            $table->string('track', 12)->nullable();
            $table->unsignedSmallInteger('year');
            $table->string('session', 10)->default('first');
            $table->string('title', 160);
            $table->string('source', 300);
            $table->json('questions');
            $table->string('status', 12)->default('draft');
            $table->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
            $table->index(['status', 'grade', 'subject']);
        });
        Schema::table('study_quizzes', function (Blueprint $table) {
            $table->foreignId('bank_paper_id')->nullable()->constrained('study_bank_papers')->nullOnDelete();
        });
        // «مدرّسين ليبيين»: teachers the owner approved; students book a lesson, ChatFlex keeps a commission.
        Schema::create('study_tutors', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->unique()->constrained()->cascadeOnDelete();
            $table->string('name', 60);
            $table->text('bio');
            $table->json('subjects');
            $table->json('grades');
            $table->string('city', 40);
            $table->decimal('price_lyd', 8, 2);
            $table->boolean('online')->default(true);
            $table->boolean('in_person')->default(false);
            $table->string('phone', 20);
            $table->string('status', 12)->default('pending');
            $table->unsignedInteger('rating_sum')->default(0);
            $table->unsignedInteger('rating_count')->default(0);
            $table->unsignedInteger('lessons')->default(0);
            $table->timestamps();
            $table->index(['status', 'city']);
        });
        Schema::create('study_bookings', function (Blueprint $table) {
            $table->id();
            $table->foreignId('student_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('tutor_id')->constrained('study_tutors')->cascadeOnDelete();
            $table->string('subject', 20);
            $table->string('grade', 10)->nullable();
            $table->string('message', 500);
            $table->string('when_text', 80)->nullable();
            $table->unsignedSmallInteger('minutes')->default(60);
            $table->decimal('price_lyd', 8, 2);
            $table->decimal('commission_lyd', 8, 2);
            $table->string('status', 12)->default('requested');
            $table->string('commission_status', 10)->nullable();
            $table->unsignedTinyInteger('rating')->nullable();
            $table->string('review', 300)->nullable();
            $table->timestamps();
            $table->index(['student_id', 'status']);
            $table->index(['tutor_id', 'status']);
        });
        // «مسار الجامعة»: a summary can come from a recorded lecture.
        Schema::table('study_notes', function (Blueprint $table) {
            $table->string('kind', 10)->default('notes');
            $table->unsignedInteger('audio_seconds')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('study_notes', function (Blueprint $table) {
            $table->dropColumn(['kind', 'audio_seconds']);
        });
        Schema::dropIfExists('study_bookings');
        Schema::dropIfExists('study_tutors');
        Schema::table('study_quizzes', function (Blueprint $table) {
            $table->dropConstrainedForeignId('bank_paper_id');
        });
        Schema::dropIfExists('study_bank_papers');
    }
};
