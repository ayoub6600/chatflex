<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // «مهام تخدم وحدها»: a long job (compare prices, a report, fill a form on a site) the
        // server works on step by step while the app is closed, then posts the result in the chat
        // and sends a push. «waiting» means it stopped to ask the customer before sending a form.
        Schema::create('agent_tasks', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('conversation_id')->nullable()->constrained('conversations')->nullOnDelete();
            $table->string('goal', 1200);
            $table->string('status', 16)->default('queued'); // queued, running, waiting, done, failed, cancelled
            $table->unsignedSmallInteger('steps')->default(0);
            $table->string('activity', 300)->nullable();
            $table->string('question', 1000)->nullable();
            $table->json('state')->nullable();
            $table->foreignId('result_message_id')->nullable()->constrained('messages')->nullOnDelete();
            $table->timestamp('started_at')->nullable();
            $table->timestamp('finished_at')->nullable();
            $table->timestamps();
            $table->index(['status', 'updated_at']);
            $table->index(['user_id', 'created_at']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('agent_tasks');
    }
};
