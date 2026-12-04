<?php

use App\Domains\Billing\DefaultPlans;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('plans', function (Blueprint $table) {
            $table->string('provider', 32)->nullable();
            $table->unsignedInteger('voice_minutes')->default(0);
        });
        Schema::table('subscriptions', function (Blueprint $table) {
            $table->unsignedInteger('voice_seconds_granted')->default(0);
            $table->unsignedInteger('voice_seconds_remaining')->default(0);
        });
        // The free tier grows from 5 to 10 messages a day, unless the owner already changed it.
        DB::table('ai_runtime_settings')->where('id', 1)->where('account_daily_limit', 5)->update(['account_daily_limit' => 10]);
        if (! app()->runningUnitTests()) {
            app(DefaultPlans::class)->install();
        }
    }

    public function down(): void
    {
        Schema::table('subscriptions', function (Blueprint $table) {
            $table->dropColumn(['voice_seconds_granted', 'voice_seconds_remaining']);
        });
        Schema::table('plans', function (Blueprint $table) {
            $table->dropColumn(['provider', 'voice_minutes']);
        });
    }
};
