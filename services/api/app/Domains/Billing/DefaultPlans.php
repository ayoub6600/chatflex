<?php

namespace App\Domains\Billing;

use Illuminate\Support\Facades\DB;

/**
 * The dinar tiers the owner approved on 2026-12-04. Each paid tier names the AI provider that
 * answers its customers; customers without a plan stay on the free models only.
 */
final class DefaultPlans
{
    /** @var list<array{code: string, name_ar: string, name_en: string, price_minor: int, period_days: int, message_units: int, voice_minutes: int, provider: string}> */
    public const TIERS = [
        ['code' => 'weekly', 'name_ar' => 'الباقة الأسبوعية', 'name_en' => 'Weekly', 'price_minor' => 5000, 'period_days' => 7,
            'message_units' => 150, 'voice_minutes' => 15, 'provider' => 'deepseek'],
        ['code' => 'monthly', 'name_ar' => 'الباقة الشهرية', 'name_en' => 'Monthly', 'price_minor' => 15000, 'period_days' => 30,
            'message_units' => 600, 'voice_minutes' => 60, 'provider' => 'deepseek'],
        ['code' => 'plus', 'name_ar' => 'باقة بلس', 'name_en' => 'Plus', 'price_minor' => 30000, 'period_days' => 30,
            'message_units' => 1500, 'voice_minutes' => 150, 'provider' => 'bedrock'],
        ['code' => 'business', 'name_ar' => 'باقة الأعمال', 'name_en' => 'Business', 'price_minor' => 60000, 'period_days' => 30,
            'message_units' => 3500, 'voice_minutes' => 400, 'provider' => 'deepseek'],
    ];

    /** Adds any missing tier. Existing plans with the same code are left as the owner edited them. */
    public function install(): int
    {
        $added = 0;
        foreach (self::TIERS as $tier) {
            if (DB::table('plans')->where('code', $tier['code'])->exists()) {
                continue;
            }
            DB::table('plans')->insert($tier + ['currency' => 'LYD', 'active' => true, 'created_at' => now(), 'updated_at' => now()]);
            $added++;
        }

        return $added;
    }
}
