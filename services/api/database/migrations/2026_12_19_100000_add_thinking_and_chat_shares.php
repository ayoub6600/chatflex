<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // «تفكير عميق»: what the model thought before answering, shown folded above the reply.
        Schema::table('messages', function (Blueprint $table) {
            $table->text('thinking')->nullable();
            $table->unsignedSmallInteger('thinking_seconds')->nullable();
        });

        // «شارك الدردشة»: a link to a read-only copy of a chat that a friend can continue in their own account.
        Schema::create('conversation_shares', function (Blueprint $table) {
            $table->id();
            $table->string('token', 32)->unique();
            $table->foreignId('conversation_id')->constrained()->cascadeOnDelete();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            // The link shows the chat up to this message: later messages stay private until shared again.
            $table->unsignedBigInteger('last_message_id');
            $table->unsignedInteger('opens')->default(0);
            $table->unsignedInteger('continues')->default(0);
            $table->timestamp('revoked_at')->nullable();
            $table->timestamps();
            $table->index(['conversation_id', 'revoked_at']);
        });

        // A friend's own copy remembers which link it came from, so opening the link twice reuses it.
        Schema::table('conversations', function (Blueprint $table) {
            $table->unsignedBigInteger('shared_from')->nullable()->index();
        });
    }

    public function down(): void
    {
        Schema::table('conversations', function (Blueprint $table) {
            $table->dropIndex(['shared_from']);
            $table->dropColumn('shared_from');
        });
        Schema::dropIfExists('conversation_shares');
        Schema::table('messages', function (Blueprint $table) {
            $table->dropColumn(['thinking', 'thinking_seconds']);
        });
    }
};
