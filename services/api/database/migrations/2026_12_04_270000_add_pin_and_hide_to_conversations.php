<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Customers pin and delete chats. A deleted chat is only hidden from the customer:
        // the owner's teaching questions and the billing ledger still point at it.
        Schema::table('conversations', function (Blueprint $table) {
            $table->timestamp('pinned_at')->nullable();
            $table->timestamp('hidden_at')->nullable();
            $table->index(['user_id', 'hidden_at', 'updated_at']);
        });
    }

    public function down(): void
    {
        Schema::table('conversations', function (Blueprint $table) {
            $table->dropIndex(['user_id', 'hidden_at', 'updated_at']);
            $table->dropColumn(['pinned_at', 'hidden_at']);
        });
    }
};
