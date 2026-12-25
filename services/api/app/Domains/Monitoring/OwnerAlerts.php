<?php

namespace App\Domains\Monitoring;

use App\Domains\Notifications\PushNotifier;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Throwable;

/** A push to the owner's phone when something needs them: a new crash, or spend near its ceiling. */
final class OwnerAlerts
{
    /** Reports arrive from phones without sign-in, so nobody can flood the owner's phone. */
    private const ERRORS_PER_DAY = 10;

    /** @param array{ar: array{0: string, 1: string}, en: array{0: string, 1: string}} $text */
    public static function send(string $key, array $text): void
    {
        try {
            if (! Cache::add('owner-alert:'.$key.':'.now('UTC')->toDateString(), 1, now()->addDay())) {
                return;
            }
            foreach (DB::table('users')->where('is_admin', true)->limit(5)->pluck('id') as $id) {
                app(PushNotifier::class)->notify((int) $id, $text);
            }
        } catch (Throwable) {
            // An alert must never break what it reports.
        }
    }

    /** One push for a problem, at most every ten minutes and ten a day; the rest wait in «الأخطاء». */
    public static function error(string $fingerprint, string $source, string $message, int $count): void
    {
        try {
            $today = 'owner-alert-errors:'.now('UTC')->toDateString();
            if ((int) Cache::get($today, 0) >= self::ERRORS_PER_DAY || ! Cache::add('owner-alert-errors:pause', 1, now()->addMinutes(10))) {
                return;
            }
            Cache::add($today, 0, now()->addDays(2));
            Cache::increment($today);
        } catch (Throwable) {
            return;
        }
        $short = mb_substr($message, 0, 120);
        self::send('error-'.$fingerprint.'-'.$count, $count > 1
            ? ['ar' => ["عطل تكرر {$count} مرة ⚠️", $short], 'en' => ["A problem happened {$count} times ⚠️", $short]]
            : ['ar' => [$source === 'app' ? 'التطبيق طاح عند زبون ⚠️' : 'عطل جديد في السيرفر ⚠️', $short],
                'en' => [$source === 'app' ? 'The app crashed for a customer ⚠️' : 'New server error ⚠️', $short]]);
    }
}
