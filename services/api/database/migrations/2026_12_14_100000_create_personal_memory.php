<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // The octopus personality picked for each chat (null = the normal assistant).
        Schema::table('conversations', function (Blueprint $table) {
            $table->string('persona', 16)->nullable();
        });
        // Long personal memory is off until the customer turns it on.
        Schema::table('users', function (Blueprint $table) {
            $table->boolean('memory_enabled')->default(false);
        });
        // What the octopus knows about one customer: only what they told it, editable and deletable by them.
        Schema::create('user_memories', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('content', 300);
            // A warm question for a later chat («كيف مشى امتحان خوك؟»), asked once.
            $table->string('follow_up', 200)->nullable();
            $table->timestamp('follow_up_after')->nullable();
            $table->timestamp('asked_at')->nullable();
            $table->string('source', 16)->default('chat');
            $table->timestamps();
            $table->index(['user_id', 'id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('user_memories');
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn('memory_enabled');
        });
        Schema::table('conversations', function (Blueprint $table) {
            $table->dropColumn('persona');
        });
    }
};
