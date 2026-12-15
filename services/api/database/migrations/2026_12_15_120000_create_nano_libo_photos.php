<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Pictures the owner uploads from the console to train «نانو ليبو», with who agreed to their use.
        Schema::create('nano_libo_photos', function (Blueprint $table) {
            $table->id();
            $table->string('category', 16);
            $table->string('path');
            $table->string('consent', 16);
            $table->string('note', 200)->nullable();
            $table->foreignId('uploaded_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('created_at')->useCurrent();
            $table->index(['category', 'id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('nano_libo_photos');
    }
};
