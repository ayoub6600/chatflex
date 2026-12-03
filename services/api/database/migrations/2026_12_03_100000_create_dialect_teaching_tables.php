<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('ai_escalations', function (Blueprint $table) {
            $table->id();
            $table->foreignId('conversation_id')->constrained()->cascadeOnDelete();
            $table->foreignId('user_message_id')->nullable()->constrained('messages')->nullOnDelete();
            $table->foreignId('assistant_message_id')->nullable()->constrained('messages')->nullOnDelete();
            $table->text('question');
            $table->string('reason', 300)->nullable();
            $table->string('status', 16)->default('pending');
            $table->text('owner_answer')->nullable();
            $table->foreignId('answered_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('answered_at')->nullable();
            $table->foreignId('reply_message_id')->nullable()->constrained('messages')->nullOnDelete();
            $table->timestamps();
            $table->index(['status', 'id']);
        });
        Schema::create('dialect_lessons', function (Blueprint $table) {
            $table->id();
            $table->string('phrase', 500);
            $table->text('guidance');
            $table->boolean('active')->default(true);
            $table->string('source', 16)->default('owner');
            $table->foreignId('escalation_id')->nullable()->constrained('ai_escalations')->nullOnDelete();
            $table->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $table->foreignId('updated_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
            $table->index(['active', 'id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('dialect_lessons');
        Schema::dropIfExists('ai_escalations');
    }
};
