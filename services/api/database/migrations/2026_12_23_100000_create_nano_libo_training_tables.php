<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // «ساعد ليبو يتعلّم من صوري»: off (null) until the customer turns it on themselves.
        Schema::table('users', function (Blueprint $table) {
            $table->timestamp('train_consent_at')->nullable();
        });

        // Pictures Libo drew for customers who agreed, waiting for the owner's review before any training.
        Schema::create('nano_libo_samples', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->unsignedBigInteger('message_id')->nullable()->index();
            $table->string('path');
            $table->char('sha256', 64)->index();
            $table->text('caption');
            $table->string('provider', 24)->nullable();
            $table->string('status', 12)->default('pending'); // pending, approved, rejected
            $table->string('reject_reason', 30)->nullable();
            $table->timestamp('reviewed_at')->nullable();
            // The version whose training set took this picture; null = new since the last training.
            $table->unsignedBigInteger('version_id')->nullable();
            $table->timestamps();
            $table->index(['status', 'id']);
            $table->index(['user_id', 'id']);
        });

        // Every trained LoRA, kept as nano-libo-v{N}.safetensors in the private Hugging Face repo.
        Schema::create('nano_libo_versions', function (Blueprint $table) {
            $table->id();
            $table->unsignedInteger('number')->unique();
            $table->string('name', 40);
            $table->string('hf_repo', 120);
            $table->string('hf_file', 120);
            $table->string('base_model', 120)->nullable();
            $table->string('status', 12)->default('candidate'); // candidate, approved, retired
            $table->unsignedInteger('parent_number')->nullable();
            $table->unsignedInteger('samples_count')->default(0);
            $table->unsignedInteger('steps')->nullable();
            $table->unsignedSmallInteger('rank')->nullable();
            $table->char('sha256', 64)->nullable();
            $table->string('note', 300)->nullable();
            // Where fal reads the file from (its own storage), so the Hugging Face repo stays private.
            $table->text('serving_url')->nullable();
            $table->timestamp('serving_url_at')->nullable();
            $table->timestamp('eval_requested_at')->nullable();
            $table->timestamp('approved_at')->nullable();
            $table->timestamp('retired_at')->nullable();
            $table->timestamps();
            $table->index('status');
        });

        Schema::create('nano_libo_train_runs', function (Blueprint $table) {
            $table->id();
            $table->unsignedInteger('version_number');
            $table->string('status', 12)->default('queued'); // queued, running, done, failed
            $table->string('trigger', 12)->default('auto'); // auto, manual
            $table->string('trainer', 12)->default('kaggle');
            $table->unsignedInteger('samples_count')->default(0);
            $table->string('dataset_path')->nullable();
            $table->string('resume_file', 120)->nullable();
            $table->string('error', 300)->nullable();
            $table->timestamp('started_at')->nullable();
            $table->timestamp('finished_at')->nullable();
            $table->timestamps();
            $table->index(['status', 'id']);
        });

        // Blind side-by-side: the same fixed prompt drawn by the approved version and by the candidate.
        Schema::create('nano_libo_eval_pairs', function (Blueprint $table) {
            $table->id();
            $table->foreignId('version_id')->constrained('nano_libo_versions')->cascadeOnDelete();
            $table->unsignedSmallInteger('prompt_index');
            $table->string('old_path');
            $table->string('new_path');
            $table->boolean('new_on_left');
            $table->string('choice', 4)->nullable(); // new, old, tie
            $table->timestamps();
            $table->unique(['version_id', 'prompt_index']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('nano_libo_eval_pairs');
        Schema::dropIfExists('nano_libo_train_runs');
        Schema::dropIfExists('nano_libo_versions');
        Schema::dropIfExists('nano_libo_samples');
        Schema::table('users', fn (Blueprint $table) => $table->dropColumn('train_consent_at'));
    }
};
