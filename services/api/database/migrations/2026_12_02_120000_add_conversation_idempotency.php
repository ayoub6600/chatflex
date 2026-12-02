<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('conversations', function (Blueprint $table) {
            $table->uuid('client_request_key')->nullable();
            $table->unique(['user_id', 'client_request_key']);
        });
        Schema::create('conversation_requests', function (Blueprint $table) {
            $table->id();
            $table->foreignId('conversation_id')->constrained()->cascadeOnDelete();
            $table->uuid('request_key');
            $table->string('content_hash', 64);
            $table->string('status', 16);
            $table->foreignId('user_message_id')->nullable()->constrained('messages')->nullOnDelete();
            $table->foreignId('assistant_message_id')->nullable()->constrained('messages')->nullOnDelete();
            $table->string('provider')->nullable();
            $table->timestamps();
            $table->unique(['conversation_id', 'request_key']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('conversation_requests');
        Schema::table('conversations', function (Blueprint $table) {
            $table->dropUnique(['user_id', 'client_request_key']);
            $table->dropColumn('client_request_key');
        });
    }
};
