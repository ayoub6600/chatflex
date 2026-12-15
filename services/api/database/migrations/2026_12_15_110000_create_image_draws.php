<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // One row per picture drawn, so the console can show what each picture service costs.
        Schema::create('image_draws', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->nullable()->constrained()->nullOnDelete();
            $table->string('provider', 24);
            $table->decimal('cost_usd', 10, 5)->default(0);
            $table->timestamp('created_at')->useCurrent();
            $table->index(['provider', 'created_at']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('image_draws');
    }
};
