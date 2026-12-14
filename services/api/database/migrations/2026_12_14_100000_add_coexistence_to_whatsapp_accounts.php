<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // «coexist»: the shop's own WhatsApp Business app number, on the shop's own WhatsApp account,
        // also used by the assistant through Cloud API (Meta's coexistence). Uses the shop's own token.
        Schema::table('whatsapp_accounts', function (Blueprint $table) {
            $table->string('mode', 16)->default('hosted');
            $table->text('access_token')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('whatsapp_accounts', function (Blueprint $table) {
            $table->dropColumn(['mode', 'access_token']);
        });
    }
};
