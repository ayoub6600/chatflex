<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // One 👍 or 👎 per assistant reply. A 👎 also opens a teaching question for the owner.
        Schema::create('message_feedback', function (Blueprint $table) {
            $table->id();
            $table->foreignId('message_id')->unique()->constrained('messages')->cascadeOnDelete();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->smallInteger('rating');
            $table->foreignId('escalation_id')->nullable()->constrained('ai_escalations')->nullOnDelete();
            $table->timestamps();
            $table->index(['rating', 'id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('message_feedback');
    }
};
