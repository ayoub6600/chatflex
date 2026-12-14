<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // «الرقم يخدم في الزوز»: a number that stays in the merchant's WhatsApp Business app and is also
        // on the Cloud API (Meta's coexistence onboarding). It lives on the merchant's own WhatsApp Business
        // account, so we keep the business token Meta gave us for it, encrypted.
        Schema::table('whatsapp_accounts', function (Blueprint $table) {
            $table->string('mode', 16)->default('hosted')->after('status'); // hosted | coexist
            $table->text('access_token')->nullable()->after('mode');
        });
    }

    public function down(): void
    {
        Schema::table('whatsapp_accounts', function (Blueprint $table) {
            $table->dropColumn(['mode', 'access_token']);
        });
    }
};
