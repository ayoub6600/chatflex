<?php

use App\Domains\Billing\DefaultPlans;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

/** The owner's Dec 14 price list: fixed dinar tiers from 25 to 300 LYD. The older tiers stop being sold. */
return new class extends Migration
{
    public function up(): void
    {
        if (app()->runningUnitTests()) {
            return;
        }
        app(DefaultPlans::class)->switchToDinarTiers();
    }

    public function down(): void
    {
        DB::table('plans')->whereIn('code', array_column(DefaultPlans::DINAR_TIERS, 'code'))->update(['active' => false, 'updated_at' => now()]);
        DB::table('plans')->whereIn('code', DefaultPlans::RETIRED)->update(['active' => true, 'updated_at' => now()]);
    }
};
