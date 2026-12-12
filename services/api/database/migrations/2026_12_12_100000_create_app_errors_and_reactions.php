<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('app_errors', function (Blueprint $table) {
            $table->id();
            $table->string('fingerprint', 64)->unique();
            $table->string('source', 16);
            $table->string('kind', 40);
            $table->string('code', 80)->nullable();
            $table->string('message', 500)->default('');
            $table->unsignedInteger('count')->default(1);
            $table->foreignId('user_id')->nullable()->constrained()->nullOnDelete();
            $table->string('platform', 40)->nullable();
            $table->string('app_version', 40)->nullable();
            $table->json('context')->nullable();
            $table->string('status', 16)->default('open')->index();
            $table->text('note')->nullable();
            $table->timestamp('first_seen_at')->nullable();
            $table->timestamp('last_seen_at')->nullable()->index();
            $table->timestamps();
        });
        Schema::table('messages', function (Blueprint $table) {
            $table->string('reaction', 16)->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('messages', fn (Blueprint $table) => $table->dropColumn('reaction'));
        Schema::dropIfExists('app_errors');
    }
};
