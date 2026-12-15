<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * The chat message an offer card belongs to (so the card comes back when the chat is reopened)
     * and the order's last known status in the partner app («السائق جاي»، «تم التوصيل»).
     */
    public function up(): void
    {
        Schema::table('link_quotes', function (Blueprint $table) {
            $table->unsignedBigInteger('message_id')->nullable()->index();
            $table->string('order_status', 24)->nullable();
            $table->string('order_status_ar', 120)->nullable();
            $table->boolean('can_cancel')->default(false);
            $table->timestamp('status_checked_at')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('link_quotes', function (Blueprint $table) {
            $table->dropIndex(['message_id']);
            $table->dropColumn(['message_id', 'order_status', 'order_status_ar', 'can_cancel', 'status_checked_at']);
        });
    }
};
