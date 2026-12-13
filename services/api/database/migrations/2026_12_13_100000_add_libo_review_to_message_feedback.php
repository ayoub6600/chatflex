<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Rated replies become Libo training data only after the owner reviews them.
        Schema::table('message_feedback', function (Blueprint $table) {
            $table->text('comment')->nullable();
            $table->string('review_status', 16)->default('pending');
            $table->text('ideal_reply')->nullable();
            $table->foreignId('reviewed_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('reviewed_at')->nullable();
            $table->index(['review_status', 'id']);
        });
    }

    public function down(): void
    {
        Schema::table('message_feedback', function (Blueprint $table) {
            $table->dropIndex(['review_status', 'id']);
            $table->dropConstrainedForeignId('reviewed_by');
            $table->dropColumn(['comment', 'review_status', 'ideal_reply', 'reviewed_at']);
        });
    }
};
