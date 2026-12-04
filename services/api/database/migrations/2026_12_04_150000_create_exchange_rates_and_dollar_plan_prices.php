<?php

use App\Domains\Billing\DefaultPlans;
use App\Domains\Billing\ExchangeRate;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('exchange_rates', function (Blueprint $table) {
            $table->id();
            $table->unsignedInteger('rate_milli');
            $table->string('source', 24);
            $table->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('created_at');
        });
        Schema::table('plans', function (Blueprint $table) {
            $table->unsignedInteger('price_usd_cents')->nullable();
        });
        foreach (DefaultPlans::USD_CENTS as $code => $cents) {
            DB::table('plans')->where('code', $code)->whereNull('price_usd_cents')->update(['price_usd_cents' => $cents]);
        }
        if (! app()->runningUnitTests()) {
            // The owner's parallel-market rate on 2026-12-04; changed later from the admin panel.
            DB::transaction(fn () => app(ExchangeRate::class)->record(11000, 'manual', null));
        }
    }

    public function down(): void
    {
        Schema::table('plans', function (Blueprint $table) {
            $table->dropColumn('price_usd_cents');
        });
        Schema::dropIfExists('exchange_rates');
    }
};
