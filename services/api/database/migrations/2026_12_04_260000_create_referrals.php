<?php

use App\Domains\Billing\Referrals;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->string('referral_code', 12)->nullable()->unique();
        });
        // A friend joins with someone's code; both get the gift when the friend first pays.
        Schema::create('referrals', function (Blueprint $table) {
            $table->id();
            $table->foreignId('referrer_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('referred_id')->unique()->constrained('users')->cascadeOnDelete();
            $table->string('status', 16)->default('pending');
            $table->timestamp('rewarded_at')->nullable();
            $table->timestamps();
            $table->index(['referrer_id', 'status']);
        });
        // Never sold: kept inactive and hidden from every plan list.
        DB::table('plans')->insertOrIgnore([
            'code' => Referrals::BONUS_PLAN, 'name_ar' => 'هدية دعوة صاحب', 'name_en' => 'Invite a friend gift',
            'price_minor' => 0, 'currency' => 'LYD', 'period_days' => 30, 'message_units' => 50,
            'active' => false, 'voice_minutes' => 0, 'created_at' => now(), 'updated_at' => now(),
        ]);
    }

    public function down(): void
    {
        DB::table('plans')->where('code', Referrals::BONUS_PLAN)->whereNotExists(
            fn ($query) => $query->select(DB::raw(1))->from('subscriptions')->whereColumn('subscriptions.plan_id', 'plans.id')
        )->delete();
        Schema::dropIfExists('referrals');
        Schema::table('users', function (Blueprint $table) {
            $table->dropUnique(['referral_code']);
            $table->dropColumn('referral_code');
        });
    }
};
