<?php

namespace App\Console\Commands;

use App\Domains\Notifications\PushNotifier;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;

/** A day before a plan ends, reminds the customer once so they can recharge in time. */
class RemindExpiringPlans extends Command
{
    protected $signature = 'plans:remind';

    protected $description = 'Notify customers whose plan ends within a day';

    public function handle(PushNotifier $push): int
    {
        $due = DB::table('subscriptions as s')->join('plans as p', 'p.id', '=', 's.plan_id')
            ->whereNull('s.expiry_reminded_at')->where('s.ends_at', '>', now())->where('s.ends_at', '<=', now()->addDay())
            ->where('p.code', '!=', 'referral_bonus')->limit(500)->get(['s.id', 's.user_id', 'p.name_ar', 'p.name_en']);
        foreach ($due as $row) {
            $claimed = DB::table('subscriptions')->where('id', $row->id)->whereNull('expiry_reminded_at')->update(['expiry_reminded_at' => now()]);
            if ($claimed === 1) {
                $push->notify((int) $row->user_id, [
                    'ar' => ['باقتك قربت تخلص ⏳', "باقة «{$row->name_ar}» تخلص خلال يوم. اشحن باش ما تتقطعش."],
                    'en' => ['Your plan ends soon ⏳', "Your {$row->name_en} plan ends within a day. Recharge to keep going."],
                ], ['screen' => 'wallet']);
            }
        }
        $this->info('Reminded '.$due->count().' plans.');

        return self::SUCCESS;
    }
}
