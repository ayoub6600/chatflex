<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('meta_pages', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('page_id', 64)->unique();
            $table->string('name', 190)->nullable();
            $table->string('ig_id', 64)->nullable()->unique();
            $table->string('ig_username', 190)->nullable();
            $table->text('access_token');
            $table->timestamps();
        });
        Schema::create('meta_messages', function (Blueprint $table) {
            $table->id();
            $table->foreignId('meta_page_id')->constrained()->cascadeOnDelete();
            $table->string('channel', 16);
            $table->string('customer_id', 64);
            $table->string('contact_name', 190)->nullable();
            $table->string('direction', 3);
            $table->string('type', 24);
            $table->text('body')->nullable();
            $table->string('mid', 190)->nullable()->unique();
            $table->timestamps();
            $table->index(['meta_page_id', 'channel', 'customer_id', 'id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('meta_messages');
        Schema::dropIfExists('meta_pages');
    }
};
