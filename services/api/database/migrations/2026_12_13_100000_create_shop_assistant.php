<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // What the merchant tells the assistant about their shop.
        Schema::create('shop_profiles', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->unique()->constrained()->cascadeOnDelete();
            $table->string('name', 120)->nullable();
            $table->text('about')->nullable();
            $table->string('hours', 300)->nullable();
            $table->string('address', 300)->nullable();
            $table->string('delivery', 500)->nullable();
            $table->string('payment', 300)->nullable();
            $table->text('notes')->nullable();
            $table->string('greeting', 300)->nullable();
            $table->boolean('auto_reply')->default(false);
            $table->timestamp('balance_warned_at')->nullable();
            $table->timestamps();
        });
        // Products (with prices) and question/answer pairs.
        Schema::create('shop_items', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('kind', 8);
            $table->string('title', 200);
            $table->text('body')->nullable();
            $table->unsignedInteger('price_dirhams')->nullable();
            $table->boolean('available')->default(true);
            $table->timestamps();
            $table->index(['user_id', 'kind', 'id']);
        });
        // Per customer: the assistant steps aside when the merchant replies or the customer needs a person.
        Schema::create('shop_contacts', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('channel', 16);
            $table->string('customer', 64);
            $table->timestamp('bot_paused_until')->nullable();
            $table->boolean('bot_off')->default(false);
            $table->boolean('needs_human')->default(false);
            $table->timestamps();
            $table->unique(['user_id', 'channel', 'customer']);
        });
        foreach (['whatsapp_messages', 'meta_messages'] as $name) {
            Schema::table($name, fn (Blueprint $table) => $table->boolean('by_bot')->default(false));
        }
    }

    public function down(): void
    {
        foreach (['whatsapp_messages', 'meta_messages'] as $name) {
            Schema::table($name, fn (Blueprint $table) => $table->dropColumn('by_bot'));
        }
        Schema::dropIfExists('shop_contacts');
        Schema::dropIfExists('shop_items');
        Schema::dropIfExists('shop_profiles');
    }
};
