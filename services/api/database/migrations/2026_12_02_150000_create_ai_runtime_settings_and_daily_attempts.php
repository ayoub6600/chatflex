<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('ai_runtime_settings', function (Blueprint $table) {
            $table->unsignedTinyInteger('id')->primary();
            $table->string('provider_override', 32)->nullable();
            $table->string('free_model', 160)->nullable();
            $table->unsignedSmallInteger('max_output_tokens')->nullable();
            $table->unsignedInteger('platform_daily_limit')->default(40);
            $table->unsignedInteger('account_daily_limit')->default(5);
            $table->unsignedInteger('revision')->default(1);
            $table->foreignId('updated_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
        });
        DB::table('ai_runtime_settings')->insert([
            'id' => 1, 'revision' => 1, 'platform_daily_limit' => 40, 'account_daily_limit' => 5,
            'created_at' => now(), 'updated_at' => now(),
        ]);
        Schema::create('ai_daily_attempts', function (Blueprint $table) {
            $table->date('day');
            $table->string('scope', 16);
            $table->unsignedBigInteger('scope_id');
            $table->unsignedInteger('attempts')->default(0);
            $table->primary(['day', 'scope', 'scope_id']);
        });
        Schema::table('admin_audit_events', fn (Blueprint $table) => $table->json('details')->nullable());
        Schema::table('conversation_requests', function (Blueprint $table) {
            $table->string('model_id', 160)->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('conversation_requests', fn (Blueprint $table) => $table->dropColumn('model_id'));
        Schema::table('admin_audit_events', fn (Blueprint $table) => $table->dropColumn('details'));
        Schema::dropIfExists('ai_daily_attempts');
        Schema::dropIfExists('ai_runtime_settings');
    }
};
