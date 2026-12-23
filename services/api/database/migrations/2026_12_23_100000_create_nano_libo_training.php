<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // «ساعد ليبو يتعلّم من صوري»: off until the customer turns it on.
        Schema::table('users', function (Blueprint $table) {
            $table->timestamp('train_consent_at')->nullable();
            $table->timestamp('train_consent_withdrawn_at')->nullable();
        });

        // Every picture that may train «نانو ليبو». Only approved rows are ever exported.
        Schema::create('nano_libo_samples', function (Blueprint $table) {
            $table->id();
            $table->string('source', 16);
            $table->foreignId('user_id')->nullable()->constrained()->cascadeOnDelete();
            $table->foreignId('photo_id')->nullable()->constrained('nano_libo_photos')->cascadeOnDelete();
            $table->unsignedBigInteger('message_id')->nullable()->index();
            $table->string('path');
            $table->string('hash', 64)->nullable()->index();
            $table->string('caption', 600);
            $table->string('category', 16);
            $table->tinyInteger('rating')->default(0);
            $table->string('status', 12)->default('pending');
            $table->string('reject_reason', 200)->nullable();
            $table->unsignedBigInteger('trained_run_id')->nullable();
            $table->timestamp('reviewed_at')->nullable();
            $table->timestamps();
            $table->index(['status', 'id']);
        });

        Schema::create('nano_libo_runs', function (Blueprint $table) {
            $table->id();
            $table->string('engine', 12);
            $table->string('status', 16)->default('queued');
            $table->unsignedInteger('photos')->default(0);
            $table->decimal('cost_usd', 10, 4)->default(0);
            $table->json('state')->nullable();
            $table->string('error', 500)->nullable();
            $table->unsignedBigInteger('version_id')->nullable();
            $table->timestamp('finished_at')->nullable();
            $table->timestamps();
        });

        Schema::create('nano_libo_versions', function (Blueprint $table) {
            $table->id();
            $table->unsignedInteger('number')->unique();
            $table->string('file');
            $table->string('hf_path')->nullable();
            $table->unsignedInteger('photos')->default(0);
            $table->string('status', 12)->default('candidate');
            $table->json('settings')->nullable();
            // Which side of the blind comparison the new version is on; never sent to the console before the choice.
            $table->char('eval_new_side', 1)->nullable();
            $table->unsignedInteger('eval_pairs')->default(0);
            $table->timestamp('chosen_at')->nullable();
            $table->timestamps();
        });

        // Pictures the owner already uploaded were chosen by the owner, so they are approved.
        DB::table('nano_libo_photos')->orderBy('id')->each(function ($photo) {
            DB::table('nano_libo_samples')->insert([
                'source' => 'owner_upload', 'photo_id' => $photo->id, 'path' => $photo->path, 'category' => $photo->category,
                'caption' => mb_substr((string) $photo->note, 0, 200), 'status' => 'approved',
                'created_at' => $photo->created_at, 'updated_at' => now(),
            ]);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('nano_libo_versions');
        Schema::dropIfExists('nano_libo_runs');
        Schema::dropIfExists('nano_libo_samples');
        Schema::table('users', fn (Blueprint $table) => $table->dropColumn(['train_consent_at', 'train_consent_withdrawn_at']));
    }
};
