<?php

namespace App\Domains\Billing;

use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * The dinar tiers the owner approved on 2026-12-04. Each paid tier names the AI provider that
 * answers its customers; customers without a plan stay on the free models only.
 */
final class DefaultPlans
{
    /** @var list<array{code: string, name_ar: string, name_en: string, price_minor: int, period_days: int, message_units: int, voice_minutes: int, image_count: int, provider: string}> */
    public const TIERS = [
        ['code' => 'weekly', 'name_ar' => 'الباقة الأسبوعية', 'name_en' => 'Weekly', 'price_minor' => 5000, 'period_days' => 7,
            'message_units' => 150, 'voice_minutes' => 15, 'image_count' => 10, 'provider' => 'deepseek'],
        ['code' => 'monthly', 'name_ar' => 'الباقة الشهرية', 'name_en' => 'Monthly', 'price_minor' => 15000, 'period_days' => 30,
            'message_units' => 600, 'voice_minutes' => 60, 'image_count' => 30, 'provider' => 'deepseek'],
        ['code' => 'plus', 'name_ar' => 'باقة بلس', 'name_en' => 'Plus', 'price_minor' => 30000, 'period_days' => 30,
            'message_units' => 1500, 'voice_minutes' => 150, 'image_count' => 80, 'provider' => 'bedrock'],
        ['code' => 'business', 'name_ar' => 'باقة الأعمال', 'name_en' => 'Business', 'price_minor' => 60000, 'period_days' => 30,
            'message_units' => 3500, 'voice_minutes' => 400, 'image_count' => 200, 'provider' => 'deepseek'],
    ];

    /** Dollar prices (cost plus the owner's profit); the dinar price follows the exchange rate. */
    public const USD_CENTS = ['weekly' => 50, 'monthly' => 150, 'plus' => 300, 'business' => 600];

    /**
     * The owner's Dec 14 price list: fixed dinar prices (the app shows the dollar value beside them),
     * all monthly, sized so a customer who uses everything still leaves a profit after card fees.
     *
     * @var list<array{code: string, name_ar: string, name_en: string, price_minor: int, period_days: int, message_units: int, voice_minutes: int, image_count: int, provider: string}>
     */
    public const DINAR_TIERS = [
        ['code' => 'start', 'name_ar' => 'باقة الانطلاقة', 'name_en' => 'Starter', 'price_minor' => 25000, 'period_days' => 30,
            'message_units' => 500, 'voice_minutes' => 20, 'image_count' => 25, 'provider' => 'deepseek'],
        ['code' => 'basic', 'name_ar' => 'الباقة الأساسية', 'name_en' => 'Basic', 'price_minor' => 40000, 'period_days' => 30,
            'message_units' => 900, 'voice_minutes' => 35, 'image_count' => 45, 'provider' => 'deepseek'],
        ['code' => 'standard', 'name_ar' => 'الباقة المميزة', 'name_en' => 'Standard', 'price_minor' => 50000, 'period_days' => 30,
            'message_units' => 1200, 'voice_minutes' => 45, 'image_count' => 60, 'provider' => 'deepseek'],
        ['code' => 'plus60', 'name_ar' => 'باقة بلس', 'name_en' => 'Plus', 'price_minor' => 60000, 'period_days' => 30,
            'message_units' => 1500, 'voice_minutes' => 60, 'image_count' => 75, 'provider' => 'deepseek'],
        ['code' => 'pro', 'name_ar' => 'باقة برو', 'name_en' => 'Pro', 'price_minor' => 100000, 'period_days' => 30,
            'message_units' => 2600, 'voice_minutes' => 100, 'image_count' => 130, 'provider' => 'deepseek'],
        ['code' => 'business150', 'name_ar' => 'باقة الأعمال', 'name_en' => 'Business', 'price_minor' => 150000, 'period_days' => 30,
            'message_units' => 4000, 'voice_minutes' => 150, 'image_count' => 200, 'provider' => 'deepseek'],
        ['code' => 'business200', 'name_ar' => 'باقة الأعمال بلس', 'name_en' => 'Business Plus', 'price_minor' => 200000, 'period_days' => 30,
            'message_units' => 5200, 'voice_minutes' => 200, 'image_count' => 260, 'provider' => 'deepseek'],
        ['code' => 'company', 'name_ar' => 'باقة الشركات', 'name_en' => 'Company', 'price_minor' => 250000, 'period_days' => 30,
            'message_units' => 6500, 'voice_minutes' => 250, 'image_count' => 325, 'provider' => 'deepseek'],
        ['code' => 'company300', 'name_ar' => 'باقة الشركات بلس', 'name_en' => 'Company Plus', 'price_minor' => 300000, 'period_days' => 30,
            'message_units' => 8000, 'voice_minutes' => 300, 'image_count' => 400, 'provider' => 'deepseek'],
    ];

    /** Tiers no longer sold; people who bought them keep what is left until it ends. */
    public const RETIRED = ['weekly', 'monthly', 'plus', 'business'];

    /** Stops selling the retired tiers and adds the dinar tiers. Returns how many were added. */
    public function switchToDinarTiers(): int
    {
        DB::table('plans')->whereIn('code', self::RETIRED)->update(['active' => false, 'updated_at' => now()]);

        return $this->installDinarTiers();
    }

    public function installDinarTiers(): int
    {
        $added = 0;
        foreach (self::DINAR_TIERS as $tier) {
            if (DB::table('plans')->where('code', $tier['code'])->exists()) {
                continue;
            }
            DB::table('plans')->insert($tier + ['currency' => 'LYD', 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
            $added++;
        }

        return $added;
    }

    /** Adds any missing tier. Existing plans with the same code are left as the owner edited them. */
    public function install(): int
    {
        $added = 0;
        foreach (self::TIERS as $tier) {
            if (DB::table('plans')->where('code', $tier['code'])->exists()) {
                continue;
            }
            $row = $tier + ['currency' => 'LYD', 'active' => true, 'created_at' => now(), 'updated_at' => now()];
            if (Schema::hasColumn('plans', 'price_usd_cents')) {
                $row['price_usd_cents'] = self::USD_CENTS[$tier['code']];
            }
            // A brand-new server runs this from a migration older than the picture quota column.
            if (! Schema::hasColumn('plans', 'image_count')) {
                unset($row['image_count']);
            }
            DB::table('plans')->insert($row);
            $added++;
        }

        return $added;
    }
}
